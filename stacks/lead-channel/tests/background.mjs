// Local fixtures only. No network, Slack credentials or Codex sessions.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import {spawnSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'
import {inbox} from '../background/dispatch.mjs'
const home=fs.mkdtempSync(os.tmpdir()+'/reader-test-')
const dir=home+'/.local/share/lead-channel/lab-lead-state'
for(const path of [dir,home+'/archive'])fs.mkdirSync(path,{recursive:true})
const file=dir+'/tasks.sqlite'
const hook=()=>{
  const r=spawnSync(process.execPath,['--no-warnings',fileURLToPath(new URL('../background/pending.mjs',import.meta.url))],{env:{HOME:home},encoding:'utf8'})
  assert.equal(r.status,0)
  return r.stdout
}
let seq=0
const put=(kind,user,channel,ts,body)=>{
  fs.writeFileSync(home+'/'+(++seq)+'.msg',`<channel source="slack" channel_id="${channel}" post_id="${ts}.1" user="${user}" kind="${kind}">\n${body}\n</channel>`)
}
const calls=[],read=[]
let offline=true
let receiptUnavailable=true
const connect=()=>inbox(file,async ({text})=>{
  read.push(text)
  if (text==='private canary'&&offline)throw Error('timeout')
  return {action:text==='private canary'?'request':text}
},async(name,args)=>{
  calls.push({name,...args})
  if(receiptUnavailable && args.emoji==='white_check_mark')throw Error('unavailable')
  if(['2.1','5.1'].includes(args.source_post))throw Error('crash after send')
  return '100.1'
})
let db=connect()
assert.equal(hook(),'')
put('peer','ground-control-lead','C1',1,'file')
put('peer','ground-control-lead','C1',1,'file')
put('peer','ground-control-lead','C1',2,'request')
put('dm','rgrashel','D1',3,'private canary')
put('alert','watcher','C2',4,'ignore')
put('alert','watcher','C2',5,'urgent')
put('reaction','rgrashel','C1',6,'request')
put('peer-reaction','shirelto-lead','C1',7,'ignore')
assert.equal(db.ingest(home,home+'/archive'),0)
assert.deepEqual(await db.drain(),['D1/3.1','C2/5.1'])
assert.equal(db.get('C2/5.1').state,'verify')
assert.equal(db.get('C1/2.1').state,'processed')
assert.equal(db.get('C1/2.1').posted,null)
assert.equal(db.get('C1/2.1').work,'open')
assert.equal(db.get('C1/6.1/rgrashel///').work,'open')
assert.equal(db.get('C1/7.1/shirelto-lead///').work,null)
assert.equal(db.get('C2/4.1').work,null)
assert.equal(db.get('C2/5.1').work,'open')
db.close()
offline=false
db=connect()
put('peer','ground-control-lead','C1',2,'request')
db.ingest(home,home+'/archive')
assert.deepEqual(await db.drain(),[])
assert.equal(read.length,8)
assert.deepEqual(calls.filter(c=>c.name==='react').map(c=>[c.post_id,c.emoji]),[['1.1','inbox_tray'],['2.1','eyes'],['3.1','eyes']])
assert.deepEqual(calls.filter(c=>c.name==='reply').map(c=>[c.channel_id,c.source_post]),[['C2','5.1']])
assert.deepEqual(calls.filter(c=>c.name==='reply').map(c=>c.source_receipt),[''])
assert(!JSON.stringify(calls).includes('private canary'))
assert(!hook().includes('private canary'))
assert.match(hook(),/lead-slack pending/)
assert.equal(db.complete('C2/5.1','test'),0)
assert.equal(db.confirm('C2/5.1','105.1'),1)
assert.equal(db.get('C2/5.1').work,'open')
assert.equal(db.confirm('C1/2.1','105.1'),0)
assert.equal(db.get('C1/2.1').work,'open')
await assert.rejects(db.answer('C1/2.1','FYI: @ground-control-lead Final answer.'),/crash after send/)
assert.equal(db.get('C1/2.1').state,'verify')
assert.equal(db.get('C1/2.1').work,'open')
assert.equal(JSON.parse(db.get('C1/2.1').plan).ack,null)
db.close()
db=connect()
assert.deepEqual(await db.drain(),[])
await assert.rejects(db.answer('C1/2.1','retry'),/No open request/)
assert.equal(calls.filter(c=>c.source_post==='2.1').length,1)
assert.equal(db.confirm('C1/2.1','106.1'),1)
assert.equal(db.get('C1/2.1').work,'done')
await assert.rejects(db.answer('C1/2.1','duplicate'),/No open request/)
assert.equal(calls.at(-1).source_pending,false)
assert.equal(calls.find(c=>c.source_post==='5.1').source_pending,true)
assert.equal(calls.at(-1).source_receipt,'eyes')
assert.throws(()=>db.complete('C1/2.1',''))
for(const row of db.pending())assert.equal(db.complete(row.id,'verified fixture'),1)
// Only the open request with eyes needs a receipt change. A failed change
// must survive restart without posting, re-reading or losing the evidence.
assert.deepEqual(await db.drain(),['D1/3.1'])
assert.equal(db.get('D1/3.1').evidence,'verified fixture')
assert.equal(db.complete('D1/3.1','duplicate'),0)
assert.match(hook(),/lead-slack pending/)
db.close()
receiptUnavailable=false
db=connect()
const offset=calls.length
assert.deepEqual(await db.drain(),[])
assert.deepEqual(await db.drain(),[])
assert.deepEqual(calls.slice(offset),[{name:'react',channel_id:'D1',post_id:'3.1',emoji:'white_check_mark'}])
assert.equal(read.length,8)
assert.equal(hook(),'')
db.close()
console.log('PASS: deduplication, interrupted send, offline model, no cross-channel replies, reactions, alerts, constant notice and evidence')

// Previous direct replies can inform follow-ups in that private conversation only.
const seen=[],sent=[]
const history=inbox(':memory:',async event=>{
  seen.push(event.previous)
  return {action:'answer',answer:'cleared'}
},async(name,args)=>{
  if(name==='reply')sent.push(args)
  return '100.2'
})
for(const [ch,ts] of [['D1',1],['D1',2],['C1',3],['D2',4],['D1',3000]]){
  const kind=ch==='C1'?'mention':'dm'
  const raw='<channel source="slack" channel_id="'+ch+'" post_id="'+ts+'.1" user="rgrashel" kind="'+kind+'">\nprivate '+ts+'\n</channel>'
  history.receive(raw)
  history.receive(raw)
  assert.deepEqual(await history.drain(),[])
}
assert.deepEqual(seen.map(h=>h.length),[0,1,0,0,0])
assert.equal(seen[1][0].question,'private 1')
assert.deepEqual(history.pending(),[])
assert.equal(sent.length,5)
history.close()
console.log('PASS: same-DM follow-up only, no cross-channel context, no duplicate final replies after an ambiguous send')

// The only untrusted model output sent as text is a short plain-language answer.
const {classify}=await import('../background/reader.mjs')
for(const answer of ['@here ping','<@X>','https://example.org','\u0000hidden','x'.repeat(801),'','  ']){
  globalThis.fetch=async()=>({ok:true,json:async()=>({choices:[{message:{content:JSON.stringify({action:'answer',answer})}}]})})
  assert.deepEqual(await classify('fake',{kind:'dm',text:'question'}),{action:'request'})
}
globalThis.fetch=async()=>({ok:true,json:async()=>({choices:[{message:{content:'{"action":"answer","answer":"OK"}'}}]})})
assert.deepEqual(await classify('fake',{kind:'dm',text:'[attached files: x]'}),{action:'request'})
console.log('PASS: redirects unsafe text and attachments for review')
