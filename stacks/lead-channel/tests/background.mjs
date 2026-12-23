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
const connect=()=>inbox(file,async ({text})=>{
  read.push(text)
  if (text==='private canary'&&offline)throw Error('timeout')
  return text==='private canary'?'request':text
},async(name,args)=>{
  calls.push({name,...args})
  if(args.source_post==='2.1')throw Error('crash after send')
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
assert.deepEqual(await db.drain(),['C1/2.1','D1/3.1'])
assert.equal(db.get('C1/2.1').state,'verify')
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
assert.deepEqual(calls.filter(c=>c.name==='reply').map(c=>[c.channel_id,c.source_post]),[['C1','2.1'],['C2','5.1'],['D1','3.1']])
assert.deepEqual(calls.filter(c=>c.name==='reply').map(c=>c.source_receipt),['eyes','','eyes'])
assert(!JSON.stringify(calls).includes('private canary'))
assert(!hook().includes('private canary'))
assert.match(hook(),/lead-slack pending/)
assert.equal(db.complete('C1/2.1','test'),0)
assert.equal(db.confirm('C1/2.1','105.1'),1)
assert.throws(()=>db.complete('C1/2.1',''))
for(const row of db.pending())assert.equal(db.complete(row.id,'verified fixture'),1)
assert.equal(hook(),'')
db.close()
console.log('PASS: deduplication, interrupted send, offline model, no cross-channel replies, reactions, alerts, constant notice and evidence')
