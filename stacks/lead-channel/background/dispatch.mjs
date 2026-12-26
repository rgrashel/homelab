// One background reader. Delivery and completion of requested work are distinct.
// Model output cannot choose the source, channel, task key, owner, or approval.
import {DatabaseSync} from 'node:sqlite'
import fs from 'node:fs'
import path from 'node:path'

import {plan} from './reader.mjs'
import {lead} from './profile.mjs'

function unpack(raw) {
  const line=raw.split('\n',1)[0]
  if (!line.startsWith('<channel source="slack" ') || !line.endsWith('>')) throw Error('Bad envelope')
  const m=Object.fromEntries([...line.matchAll(/ (\w+)="([^"]*)"/g)].map(([,k,v])=>[k,v]))
  if (!/^[CDG][A-Z0-9]+$/.test(m.channel_id)||!/^\d+\.\d+$/.test(m.post_id)) throw Error('Bad source')
  const reaction=m.kind.endsWith('reaction')
  const id=[m.channel_id,m.post_id,...(reaction?[m.user,m.action,m.emoji,m.event_ts]:[])].join('/')
  return {...m,id}
}
const body=raw=>raw.slice(raw.indexOf('\n')+1,raw.lastIndexOf('\n'))
export function source(raw){return {...unpack(raw),text:body(raw)}}
export function inbox(filename,classify,slack,statusRequest) {
  const db=new DatabaseSync(filename,{readOnly:!slack})
  if(slack) db.exec(`PRAGMA synchronous=FULL;
    PRAGMA busy_timeout=3000;
    CREATE TABLE IF NOT EXISTS events (
      id TEXT PRIMARY KEY, raw TEXT NOT NULL, state TEXT DEFAULT 'queued',
      plan TEXT, posted TEXT, owner TEXT, work TEXT, evidence TEXT
    );`)

  const get=id=>db.prepare('SELECT * FROM events WHERE id=?').get(id)
  // Reserve one reminder for all still-open work. A receipt or reminder never
  // completes an event. Leave ordinary run lookups with the dedicated worker.
  const needsLead = `state='processed' AND owner=? AND work='open'
    AND json_extract(plan,'$.action') IN ('request','urgent')
    AND json_extract(plan,'$.wake') IS NULL
    AND (json_extract(plan,'$.run') IS NULL OR
      (json_extract(plan,'$.attempts')>=3 AND json_extract(plan,'$.retryAt')<=?))`
  const insert=db.prepare('INSERT INTO events(id,raw) VALUES(?,?) ON CONFLICT(id) DO NOTHING')
  function receive(raw){
    const m=unpack(raw)
    insert.run(m.id,raw)
    return m.id
  }
  function context(m){
    // Only direct Q&A with the same owner in the same DM. A public request
    // cannot bring DM text, other channels, or operational notes into a reply.
    if(m.kind!=='dm'||m.user!=='rgrashel'||!m.channel_id.startsWith('D'))return []
    return db.prepare(`SELECT raw,plan FROM events WHERE id LIKE ? AND state='processed'
      AND json_extract(plan,'$.action')='answer' AND posted IS NOT NULL
      ORDER BY rowid DESC LIMIT 3`).all(m.channel_id+'/%').reverse()
      .filter(e=>{const other=unpack(e.raw);return other.kind==='dm'&&other.user===m.user&&
        Number(other.post_id)<Number(m.post_id)&&Number(m.post_id)-Number(other.post_id)<1800})
      .map(e=>({question:body(e.raw).slice(0,800),answer:JSON.parse(e.plan).reply}))
  }
  function ingest(dir,archive) {
    let bad=0
    for(const file of fs.readdirSync(dir).filter(f=>f.endsWith('.msg')).sort()){
      const raw=fs.readFileSync(path.join(dir,file),'utf8')
      try { receive(raw) } catch (err) {
        if(err.code==='ERR_SQLITE_ERROR')throw err
        bad++
        continue
      }
      if(archive)fs.renameSync(path.join(dir,file),path.join(archive,file))
    }
    return bad
  }
  async function dispatch(e) {
    const m=unpack(e.raw), id=m.id
    const input={channel_id:m.channel_id,post_id:m.post_id}
    if(e.state==='settling'){
      // An operator verified completion without a reply. Retry only the
      // original receipt, even if the service restarts during this call.
      await slack('react',{...input,emoji:'white_check_mark'})
      return db.prepare("UPDATE events SET state='processed' WHERE id=? AND state='settling'").run(id)
    }
    if(e.state==='queued'){
      const text=body(e.raw)
      const run=statusRequest?.(m,text)
      const choice=run?{action:'request'}:await classify({kind:m.kind,user:m.user,text,tz:m.tz,previous:context(m)})
      const decision={...plan(m,choice),action:choice.action}
      if(run)decision.run=run
      db.prepare("UPDATE events SET plan=?, state='read', owner=?,work=? WHERE id=? AND state='queued'")
        .run(JSON.stringify(decision),decision.work?lead:null,decision.work?'open':null,id)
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
    await send(m,decision)
  }
  async function send(m,decision){
    const post=await slack('reply',{channel_id:m.channel_id,source_post:m.post_id,source_pending:decision.work,
      source_receipt:decision.receipt,link_source:m.kind==='alert'||(m.kind==='peer'&&decision.action==='urgent'),
      text:decision.reply})
    if(!/^\d+\.\d+$/.test(post)) throw Error('Unconfirmed post')
    if(!confirm(m.id,post))throw Error('Post confirmation failed')
    return post
  }
  async function answer(id,text) {
    const row=get(id)
    if(!row||row.state!=='processed'||row.work!=='open'||!text?.trim())throw Error('No open request or empty reply')
    const m=unpack(row.raw), initial=JSON.parse(row.plan)
    if(!['dm','mention','thread','all','peer','alert'].includes(m.kind))throw Error('No reply for this event')
    const decision={...initial,action:'followup',ack:row.posted,work:false,reply:text.trim()}
    // Atomically take responsibility for the final reply. Keep unknown
    // outcomes for manual verification instead of sending twice after restart.
    const claimed=db.prepare(`UPDATE events SET state='verify',plan=?,posted=NULL
      WHERE id=? AND work='open' AND state='processed'`).run(JSON.stringify(decision),id)
    if(!claimed.changes)throw Error('Request already claimed')
    return send(m,decision)
  }
  function confirm(id,post){
    if(!/^\d+\.\d+$/.test(post)) throw Error('Invalid Slack timestamp')
    if(['answer','followup'].includes(JSON.parse(get(id)?.plan||'{}').action)){
      return db.prepare("UPDATE events SET state='processed',posted=?,work='done',evidence=? WHERE id=? AND state='verify'")
        .run(post,'Answered in Slack at '+post,id).changes
    }
    return db.prepare("UPDATE events SET state='processed', posted=? WHERE id=? AND state='verify'").run(post,id).changes
  }
  let running=false
  return {receive, ingest, get, confirm, answer, close:()=>db.close(),
    pending:()=>db.prepare("SELECT id,state,owner,work,json_extract(plan,'$.action') AS action FROM events WHERE state!='processed' OR work='open' ORDER BY rowid").all(),
    recent:()=>db.prepare("SELECT id,state,work,json_extract(plan,'$.action') AS action FROM events ORDER BY rowid DESC LIMIT 25").all(),
    needsLead:now=>!!db.prepare('SELECT 1 FROM events WHERE '+needsLead+' LIMIT 1').get(lead,now),
    claimWake:now=>db.prepare("UPDATE events SET plan=json_set(plan,'$.wake',?) WHERE "+needsLead)
      .run(now,lead,now).changes,
    releaseWake:now=>db.prepare("UPDATE events SET plan=json_remove(plan,'$.wake') WHERE owner=? AND work='open' AND json_extract(plan,'$.wake')=?")
      .run(lead,now).changes,
    // Only the singleton reader can reserve work. A crash leaves an open
    // request, with a bounded retry budget. A Slack send has its own claim.
    reserveStatus(id,attempts,now){
      return db.prepare(`UPDATE events SET plan=json_set(plan,'$.attempts',?,'$.retryAt',?)
        WHERE id=? AND state='processed' AND work='open' AND owner=?
        AND json_extract(plan,'$.action')='request' AND json_extract(plan,'$.run') IS NOT NULL
        AND coalesce(json_extract(plan,'$.attempts'),0)=?`).run(attempts+1,now+60000,id,lead,attempts).changes
    },
    complete(id,evidence){
      if(!evidence?.trim())throw Error('Evidence required')
      return db.prepare(`UPDATE events SET work='done',evidence=?,
        state=CASE WHEN json_extract(plan,'$.receipt')='eyes' THEN 'settling' ELSE 'processed' END
        WHERE id=? AND work='open' AND state='processed'`).run(evidence,id).changes
    },
    async drain(){
      if(running)throw Error('Already reading')
      running=true
      try{
        const failed=[]
        for(const row of db.prepare("SELECT * FROM events WHERE state IN ('queued','read','acknowledged','settling') ORDER BY rowid").all()){
          try{await dispatch(row)}catch{failed.push(row.id)}
        }
        return failed
      }finally{running=false}
    }
  }
}
