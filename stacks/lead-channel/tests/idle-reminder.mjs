// Exercise the production inbox against captured deliveries. No live Slack or Codex.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import {inbox} from '../background/dispatch.mjs'
import {lead} from '../background/profile.mjs'
import {reminder,startReminder} from '../background/reminder.mjs'
import {statusRequest} from '../background/status-worker.mjs'

const file=fs.mkdtempSync(os.tmpdir()+'/lead-wake-')+'/test.sqlite'
const sent=[],calls=[]
const connect=()=>inbox(file,async({text})=>{
  if(text==='routine')return {action:'ignore'}
  if(text==='fyi')return {action:'file'}
  if(text==='simple')return {action:'answer',answer:'OK'}
  return {action:'request'}
},async(name,args)=>{
  calls.push({name,...args})
  if(name==='reply'&&args.source_post==='8.1')throw Error('uncertain Slack delivery')
  return '10.1'
},statusRequest)
let db=connect()
delete process.env.LEAD_WAKE_THREAD
assert.equal(startReminder(db),undefined)
const ready=()=>true, capture=text=>sent.push(text)
let tick=reminder(db,ready,capture)
function put(n,text='private details',kind='dm',user='rgrashel'){
  const channel=kind==='dm'?'D1':'C1'
  const raw='<channel source="slack" channel_id="'+channel+'" post_id="'+n+'.1" user="'+user+'" kind="'+kind+'">\n'+text+'\n</channel>'
  const id=db.receive(raw)
  assert.equal(db.receive(raw),id)
  return id
}
put(1,'routine','alert','watcher')
put(2,'fyi','peer','ground-control-lead')
put(3,'simple')
assert.deepEqual(await db.drain(),[])
assert.deepEqual(db.pending(),[])
// Retained operator reactions can be reviewed with the next prompt. A
// reaction without an actionable decision must not start its own turn.
const reaction=put(13,'routine','reaction')
await db.drain()
await reminder(db,()=>assert.fail('unnecessary Orca check'),capture)()
assert.equal(db.complete(reaction,'No action requested'),1)
assert.equal(calls.filter(c=>c.name==='reply').length,1)
const a=put(4),b=put(5,'private details','peer','ground-control-lead')
assert.deepEqual(await db.drain(),[])
assert.equal(await reminder(db,()=>false,capture)(),'held')
assert.equal(sent.length,0)
assert.equal(await reminder(db,async()=>{put(6,'private details','alert','watcher');await db.drain();return true},capture)(),'queued')
assert.deepEqual(sent,['Slack inbox · Check `lead-slack pending` and handle open requests in Slack.'])
assert.equal(db.pending().length,3)
assert(db.pending().every(p=>p.owner===lead&&p.work==='open'))
db.close()
db=connect()
tick=reminder(db,ready,capture)
assert.equal(put(4),a)
await db.drain()
await tick()
assert.equal(sent.length,1)
await db.answer(a,'Verified')
db.complete(b,'already resolved')
db.complete('C1/6.1','resolved')
await db.drain()
assert.deepEqual(db.pending(),[])

const during=put(7)
await db.drain()
await reminder(db,async()=>{await db.answer(during,'Done');return true},capture)()
const uncertain=put(8)
await db.drain()
await assert.rejects(db.answer(uncertain,'Sent once'),/uncertain/)
await tick()
assert.equal(sent.length,1)
assert.equal(db.get(uncertain).state,'verify')
db.confirm(uncertain,'11.4')

const retry=put(9)
await db.drain()
let tries=0
const outage=reminder(db,ready,()=>{
  if(++tries===1)throw Object.assign(Error('rejected'),{code:1})
})
const now=Date.now
try{
  assert.equal(await outage(),'retry')
  assert(db.needsLead(Date.now()))
  await outage()
  assert.equal(tries,1)
  Date.now=()=>now()+61000
  assert.equal(await outage(),'queued')
  assert.equal(tries,2)
  assert.equal(db.get(retry).work,'open')
}finally{Date.now=now}
put(10)
await db.drain()
assert.equal(await reminder(db,ready,()=>{throw Object.assign(Error(),{killed:true})})(),'uncertain')
await tick()
assert.equal(sent.length,1)
put(11)
await db.drain()
const overlap=reminder(db,ready,capture)
await Promise.all([overlap(),overlap(),tick()])
assert.equal(sent.length,2)

if(lead==='lab-lead'){
  const status=put(12,'Check run 304')
  await db.drain()
  const t=Date.now()
  assert.equal(db.needsLead(t),false)
  for(let i=0;i<3;i++){
    assert.equal(db.needsLead(t+i*60000),false)
    assert(db.reserveStatus(status,i,t+i*60000))
  }
  assert.equal(db.needsLead(t+179999),false)
  assert.equal(db.needsLead(t+180000),true)
}
db.close()
console.log('PASS',lead,'idle batching, ownership, race, restart, retry, unknown delivery and run worker')
