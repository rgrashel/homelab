// One background reader. Delivery and completion of requested work are distinct.
// Model output cannot choose the source, channel, task key, owner, or approval.
import {DatabaseSync} from 'node:sqlite'
import fs from 'node:fs'
import path from 'node:path'

import {plan} from './reader.mjs'

function unpack(raw) {
  const line=raw.split('\n',1)[0]
  if (!line.startsWith('<channel source="slack" ') || !line.endsWith('>')) throw Error('Bad envelope')
  const m=Object.fromEntries([...line.matchAll(/ (\w+)="([^"]*)"/g)].map(([,k,v])=>[k,v]))
  if (!/^[CDG][A-Z0-9]+$/.test(m.channel_id)||!/^\d+\.\d+$/.test(m.post_id)) throw Error('Bad source')
  const reaction=m.kind.endsWith('reaction')
  const id=[m.channel_id,m.post_id,...(reaction?[m.user,m.action,m.emoji,m.event_ts]:[])].join('/')
  return {...m,id}
}
export function inbox(filename,classify,slack) {
  const db=new DatabaseSync(filename)
  db.exec(`PRAGMA synchronous=FULL;
    PRAGMA busy_timeout=3000;
    CREATE TABLE IF NOT EXISTS events (
      id TEXT PRIMARY KEY, raw TEXT NOT NULL, state TEXT DEFAULT 'queued',
      plan TEXT, posted TEXT, owner TEXT, work TEXT, evidence TEXT
    );`)

  const get=id=>db.prepare('SELECT * FROM events WHERE id=?').get(id)
  function ingest(dir,archive) {
    let bad=0
    const insert=db.prepare('INSERT INTO events(id,raw) VALUES(?,?) ON CONFLICT(id) DO NOTHING')
    for(const file of fs.readdirSync(dir).filter(f=>f.endsWith('.msg')).sort()){
      const raw=fs.readFileSync(path.join(dir,file),'utf8')
      let m
      try { m=unpack(raw) } catch { bad++;continue }
      insert.run(m.id,raw)
      if(archive)fs.renameSync(path.join(dir,file),path.join(archive,file))
    }
    return bad
  }
  async function dispatch(e) {
    const m=unpack(e.raw), id=m.id
    const input={channel_id:m.channel_id,post_id:m.post_id}
    if(e.state==='queued'){
      const action=await classify({kind:m.kind,user:m.user,text:e.raw.slice(e.raw.indexOf('\n')+1,e.raw.lastIndexOf('\n'))})
      const decision={...plan(m,action),action}
      db.prepare("UPDATE events SET plan=?, state='read', owner=?,work=? WHERE id=? AND state='queued'")
        .run(JSON.stringify(decision),decision.work?'lab-lead':null,decision.work?'open':null,id)
    }
    const decision=JSON.parse(get(id).plan)
    if(get(id).state==='read'){
      if(decision.receipt) await slack('react',{...input,emoji:decision.receipt})
      db.prepare("UPDATE events SET state='acknowledged' WHERE id=? AND state='read'").run(id)
    }
    if(!decision.reply) return db.prepare("UPDATE events SET state='processed' WHERE id=?").run(id)
    // A timeout or crash after this point must not blindly resend a Slack post.
    const claimed=db.prepare("UPDATE events SET state='verify' WHERE id=? AND state='acknowledged'").run(id)
    if (!claimed.changes) return
    // The receipt was acknowledged before this reply was claimed. A bridge
    // restart or history recovery may leave no matching in-memory entry.
    const post=await slack('reply',{channel_id:m.channel_id,source_post:m.post_id,
      source_receipt:decision.receipt,link_source:m.kind==='alert'||(m.kind==='peer'&&decision.action==='urgent'),
      text:decision.reply})
    if(!/^\d+\.\d+$/.test(post)) throw Error('Unconfirmed post')
    confirm(id,post)
  }
  function confirm(id,post){
    if(!/^\d+\.\d+$/.test(post)) throw Error('Invalid Slack timestamp')
    return db.prepare("UPDATE events SET state='processed', posted=? WHERE id=? AND state='verify'").run(post,id).changes
  }
  let running=false
  return {ingest, get, confirm, close:()=>db.close(),
    pending:()=>db.prepare("SELECT id,state,owner,work,json_extract(plan,'$.action') AS action FROM events WHERE state!='processed' OR work='open' ORDER BY rowid").all(),
    recent:()=>db.prepare("SELECT id,state,work,json_extract(plan,'$.action') AS action FROM events ORDER BY rowid DESC LIMIT 25").all(),
    complete(id,evidence){
      if(!evidence?.trim())throw Error('Evidence required')
      return db.prepare("UPDATE events SET work='done',evidence=? WHERE id=? AND work='open' AND state='processed'").run(evidence,id).changes
    },
    async drain(){
      if(running)throw Error('Already reading')
      running=true
      try{
        const failed=[]
        for(const row of db.prepare("SELECT * FROM events WHERE state IN ('queued','read','acknowledged') ORDER BY rowid").all()){
          try{await dispatch(row)}catch{failed.push(row.id)}
        }
        return failed
      }finally{running=false}
    }
  }
}
