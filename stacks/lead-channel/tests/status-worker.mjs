// All requests, responses, panes and Slack sends are local fixtures.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import {inbox} from '../background/dispatch.mjs'
import {idlePane,queue,statusRequest} from '../background/status-worker.mjs'
import {exchange,infer,readState} from '../background/worker-host.mjs'

const dm={kind:'dm',user:'rgrashel'}, peer={kind:'peer',user:'ground-control-lead'}
const question='Please check the current state of Ground Control run 304 and report it here.'
assert.equal(statusRequest(peer,'@lab-lead '+question),304)
assert.equal(statusRequest(dm,'What is the status of GC run #273?'),273)
assert.equal(statusRequest(dm,'How is run 12 doing?'),12)
assert.equal(statusRequest(dm,'Please check run 3 in Ground Control and report its current state.'),3)
for(const text of ['@shirelto-lead '+question,'FYI: @lab-lead '+question,'Do not check run 304.',
  'run 34','check run 0','run -1 status','check run 5 and stop it','check run 1 then check run 2',
  'check run 31/../32','check run 17\n[attached files: x]','check run 8 and send it to @here'])
  assert.equal(statusRequest(dm,text),undefined,text)
for(const m of [{kind:'all',user:dm.user},{kind:'alert',user:'watcher'},{...peer,user:'lab-lead'},
  {...peer,user:'user'},{...dm,user:'user'}])assert.equal(statusRequest(m,'@lab-lead '+question),undefined)
assert.equal(statusRequest(peer,question),undefined)

const terminal={worktreePath:'/work',worktreeId:'W',tabId:'T',leafId:'L',connected:true,orphaned:false}
const agent={kind:'terminal',agent:'codex',worktreeId:'W',paneKey:'T:L',state:'done'}
assert.equal(idlePane(terminal,[agent],'/work'),true)
for(const edit of [{state:'working'},{state:'waiting'},{state:undefined},{paneKey:'other'},
  {agent:'claude'},{worktreeId:'other'}])assert.equal(idlePane(terminal,[{...agent,...edit}],'/work'),false)
for(const edit of [{connected:false},{worktreePath:'/other'},{orphaned:true},
  {writable:false},{agentWait:{type:'question'}},{agentIdentity:'claude'}])
  assert.equal(idlePane({...terminal,...edit},[agent],'/work'),false)
assert.equal(idlePane(terminal,[agent,agent],'/work'),false)
assert.equal(idlePane(terminal,[],'/work'),false)

const file=fs.mkdtempSync(os.tmpdir()+'/status-worker-')+'/inbox.sqlite'
const posts=[],receipts=[]
const connect=()=>inbox(file,async()=>({action:'request',run:666}),async (name,args)=>{
  if(name==='react'){receipts.push(args);return 'ok'}
  posts.push(args)
  if(args.source_post==='4.1')throw Error('uncertain')
  return '10.5'
},statusRequest)
let db=connect(), available=false
async function insert(n,text=question,actor=dm){
  const channel=actor.kind==='dm'?'D111':'C111'
  const msg='<channel source="slack" channel_id="'+channel+'" post_id="'+n+'.1" user="'+actor.user+'" kind="'+actor.kind+'">\n'+text+'\n</channel>'
  const id=db.receive(msg)
  assert.equal(db.receive(msg),id)
  assert.deepEqual(await db.drain(),[])
  return id
}
const other=await insert(1,'check run 3 and then stop it')
const target=await insert(2,'@lab-lead '+question,peer)
let checks=0
const check=async run=>{checks++;assert.equal(run,304);return 'DONE'}
assert.equal(await queue(db,()=>available,check)(),'held')
assert.equal(checks,0)
assert.equal(receipts.length,2)
assert.equal(posts.length,0)
db.close()
db=connect()
available=true
const tick=queue(db,()=>available,check)
assert.deepEqual(await Promise.all([tick(),tick()]),['sent','busy'])
assert.equal(await tick(),'empty')
assert.equal(checks,1)
assert.equal(posts.length,1)
assert.equal(posts[0].text,'FYI: @ground-control-lead Ground Control run 304 is DONE.')
assert.equal(posts[0].channel_id,'C111')
assert.equal(posts[0].source_post,'2.1')
assert.equal(posts[0].source_receipt,'eyes')
assert.equal(db.get(other).work,'open')
assert.equal(db.get(target).work,'done')
assert.equal(db.get(target).posted,'10.5')
const changed=await insert(3)
assert.equal(await queue(db,()=>true,async()=>{db.complete(changed,'answered elsewhere');return 'DONE'})(),'changed')
assert.equal(posts.length,1)
const uncertain=await insert(4)
await assert.rejects(tick(),/uncertain/)
assert.equal(db.get(uncertain).state,'verify')
db.close()
db=connect()
assert.equal(await queue(db,()=>true,check)(),'empty')
assert.equal(posts.length,2)
const retry=await insert(5)
const bad=queue(db,()=>true,async()=>{throw Error('offline')})
const now=Date.now
try{
  for(let i=0;i<3;i++){
    Date.now=()=>now()+i*65000
    await assert.rejects(bad(),/offline/)
    assert.equal(await bad(),'empty')
  }
  Date.now=()=>now()+4*65000
  assert.equal(await bad(),'empty')
  assert.equal(db.get(retry).work,'open')
  const again=await insert(6)
  let gate=0
  assert.equal(await queue(db,()=>++gate===1,check)(),'held')
  assert.equal(db.get(again).work,'open')
  assert.equal(posts.length,2)
  Date.now=()=>now()+5*65000
  assert.equal(await queue(db,()=>true,check)(),'sent')
  assert.equal(posts.at(-1).text,'@rgrashel Ground Control run 304 is DONE.')
  assert.equal(db.get(again).work,'done')
}finally{Date.now=now;db.close()}

const model={model:'deepseek-v4.1-flash',store:false,stream:true,input:[],
  tools:['read_assigned','verify_run'].map(name=>({type:'function',name}))}
for(const change of [{model:'other'},{store:true},{input:[{role:'user'}]},{tools:[]},
  {tools:[...model.tools,{type:'function',name:'shell'}]}])
  await assert.rejects(infer({...model,...change},'token',()=>assert.fail('network reached')),/model scope/)
const out=await infer({...model,api_base:'other',webhook:'forbidden'},'token',async(url,opts)=>{
  assert.equal(url,'https://llm.lab.shirelto.com/v1/responses')
  assert.equal(opts.redirect,'error')
  assert(!/other|forbidden|token/.test(opts.body))
  return new Response('events')
})
assert.equal(Buffer.from(out,'base64').toString(),'events')
const fetchRun=data=>async(url,opts)=>{
  assert.equal(url,'https://gc2.lab.shirelto.com/api/runs/304')
  assert(!opts.headers&&!opts.body)
  assert.equal(opts.redirect,'error')
  return Response.json(data)
}
assert.equal(await readState(304,fetchRun({id:304,state:'DONE',brief:'private'})),'DONE')
for(const data of [{id:305,state:'DONE'},{id:304,state:'@here'},{id:304,state:'DONE now'}])
  await assert.rejects(readState(304,fetchRun(data)),/invalid run response/)
const line=(type,payload)=>JSON.stringify({type,payload})
const prompt=line('inference',model), read=line('read_assigned',{}), verify=line('verify_run',{run:304}), result=line('result','DONE')
const talk=lines=>exchange(304,lines,()=>{},async()=>out,check)
assert.equal(await talk([prompt,read,prompt,verify,prompt,result]),'DONE')
for(const seq of [[result],[prompt,verify],[prompt,read,read],[prompt,read,verify,verify],
  [prompt,read,line('verify_run',{run:305})],[prompt,read,line('verify_run',{run:304,url:'elsewhere'})],
  [prompt,read,verify,line('result','FAILED')],[prompt,read,verify],[prompt,read,verify,result,result]])
  await assert.rejects(talk(seq))
console.log('PASS: direct status scope, idle and busy, durable claims, operator race, bounded retries, uncertain sends, model scope, checked API result')
