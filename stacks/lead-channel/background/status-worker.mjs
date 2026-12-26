import {execFile} from 'node:child_process'
import {promisify} from 'node:util'
import {readFileSync} from 'node:fs'
import os from 'node:os'
import {source} from './dispatch.mjs'
import {lead} from './profile.mjs'
import {plan} from './reader.mjs'
import {runWorker} from './worker-host.mjs'

// Only a direct, single-purpose question authorizes the status lookup.
// All other messages still pass through the ordinary reader.
export function statusRequest(m,text){
  if(lead!=='lab-lead'||text.length>350)return
  const addressed=/^@lab-lead[,:]?\s+/i
  if(m.kind==='peer'){
    if(!addressed.test(text)||!/^[a-z0-9-]+-lead$/.test(m.user)||m.user===lead)return
  }else if(m.user!=='rgrashel'||!['dm','mention','thread'].includes(m.kind)||
    (m.kind==='mention'&&!addressed.test(text)))return
  const q=text.trim().replace(addressed,'').toLowerCase().replace(/\s+/g,' ')
    .replace(/[?!.]$/,'').replace(/^(?:(?:could|can|would) you )?(?:please )?/,'')
  const match=/^(?:(?:what is|what's|check|report|tell me|show me) (?:the )?(?:current )?(?:state|status) (?:of|for|on) |(?:check|how is|how's) )?(?:(?:ground control|gc2?) )?run #?([1-9]\d{0,9})(?: in (?:ground control|gc2?))?(?: (?:status|state|doing|and report (?:it|(?:its |the )?(?:current )?(?:state|status))(?: here)?))?$/.exec(q)
  if(match&&/\b(status|state|check|how)\b/.test(q))return Number(match[1])
}

export function idlePane(terminal,agents,dir){
  if(!dir||!terminal?.connected||terminal.orphaned!==false||terminal.worktreePath!==dir||
     terminal.agentWait||terminal.writable===false||terminal.agentIdentity&&terminal.agentIdentity!=='codex'||
     !terminal.worktreeId||!terminal.tabId||!terminal.leafId)return false
  const matching=agents.filter(a=>a.kind==='terminal'&&a.agent==='codex'&&a.worktreeId===terminal.worktreeId)
  return matching.length===1&&matching[0].paneKey===terminal.tabId+':'+terminal.leafId&&matching[0].state==='done'
}

const home=os.homedir()
async function orca(...args){
  const {stdout}=await promisify(execFile)(home+'/.local/bin/orca-ide',[...args,'--json'],{timeout:4000})
  return JSON.parse(stdout).result
}
export async function idle(){
  try{
    const handle=readFileSync(home+'/.local/state/lead-channel/'+lead+'.orca-terminal','utf8').trim()
    const {terminal}=await orca('terminal','show','--terminal',handle)
    return terminal.handle===handle&&idlePane(terminal,(await orca('agent','list')).agents,process.env.LEAD_DIR)
  }catch{return false}
}

function open(db,id){
  const row=db.get(id)
  if(row?.state!=='processed'||row.work!=='open'||row.owner!==lead||row.posted)return
  const {action,run,attempts=0,retryAt=0}=JSON.parse(row.plan)
  if(action!=='request'||!run)return
  const m=source(row.raw)
  if(m.id===id&&statusRequest(m,m.text)===run)return {id,run,m,attempts,retryAt}
}

export function queue(db,isIdle,worker){
  let busy=false
  return async function tick(){
    if(busy)return 'busy'
    busy=true
    try{
      const task=db.pending().map(({id})=>open(db,id)).find(t=>t&&t.attempts<3&&t.retryAt<=Date.now())
      if(!task)return 'empty'
      if(!await isIdle())return 'held'
      const {id,run,m,attempts}=task
      if(!db.reserveStatus(id,attempts,Date.now()))return 'changed'
      const state=await worker(run)
      if(typeof state!=='string'||!/^[A-Z][A-Z_]{0,39}$/.test(state))throw Error('invalid state')
      // The foreground lead may have completed this while the worker ran.
      if(!await isIdle())return 'held'
      const current=open(db,id)
      if(current?.run!==run||current.attempts!==attempts+1)return 'changed'
      const answer='Ground Control run '+run+' is '+state+'.'
      await db.answer(id,plan(m,{action:'answer',answer}).reply)
      return 'sent'
    }finally{busy=false}
  }
}

export function startWorker(db){
  if(lead!=='lab-lead'||process.env.LEAD_RUN_WORKER!=='1')return
  const tick=queue(db,idle,run=>{
    // A missing worker key leaves the task open. The Slack service stays up.
    const key=readFileSync(home+'/.config/lead-channel/'+lead+'.worker-key','utf8').trim()
    if(!key)throw Error('Missing worker key')
    return runWorker(run,{image:process.env.LEAD_WORKER_IMAGE,user:process.env.LEAD_WORKER_USER,key})
  })
  let last
  console.log('Read-only run status worker enabled')
  // Never block Slack receipts, normal answers or the MCP socket on a worker.
  return ()=>tick().then(result=>{
    if(result==='busy')return
    if(result==='sent'||(result==='held'&&last!==result))console.log('Run status worker:',result)
    last=result
  }).catch(()=>console.error('Run status not confirmed. Check the inbox.'))
}
