// One fixed nudge to the existing interactive thread. No Slack text or
// identifiers, terminal keystrokes, resume, or separate agent session.
import fs from 'node:fs'
import os from 'node:os'
import {execFile} from 'node:child_process'
import {promisify} from 'node:util'
import {lead} from './profile.mjs'
import {idle} from './status-worker.mjs'

const codex=os.homedir()+'/.local/bin/codex'
const message='Slack inbox · Check `lead-slack pending` and handle open requests in Slack.'

// Orca reports pane state, but not the thread UUID. Require a single local
// instance of the managed launcher with that exact rollout still open.
export function running(thread,dir){
  const binary=fs.realpathSync(codex)
  let count=0
  for(const pid of fs.readdirSync('/proc')){
    if(!/^\d+$/.test(pid))continue
    const root='/proc/'+pid
    try{
      if(fs.readlinkSync(root+'/exe')!==binary||fs.readlinkSync(root+'/cwd')!==dir)continue
      const args=fs.readFileSync(root+'/cmdline','utf8').split('\0')
      if(args[1]!=='-p'||args[2]!==lead||args[3]!=='resume'||args[4]!==thread)continue
      if(!fs.readdirSync(root+'/fd').some(fd=>{
        try{
          const file=fs.readlinkSync(root+'/fd/'+fd)
          return file.includes('/sessions/')&&file.endsWith('-'+thread+'.jsonl')
        }catch{return false}
      }))return false
      count++
    }catch{} // Other users' processes and processes exiting during the scan.
  }
  return count===1
}

export function reminder(db,ready,send){
  let busy=false,retryAt=0
  return async function tick(){
    if(busy||Date.now()<retryAt||!db.needsLead(Date.now()))return
    busy=true
    try{
      if(!await ready())return 'held'
      // Work may have been completed during the Orca calls.
      const now=Date.now()
      if(!db.claimWake(now))return
      try{
        await send(message)
        return 'queued'
      }catch(err){
        // No automatic replay on timeout, signal or crash. The pending hook
        // still covers open work even when the enqueue result is unknown.
        if(!err.killed&&(Number.isInteger(err.code)||['ENOENT','EACCES'].includes(err.code))){
          db.releaseWake(now)
          retryAt=now+60000
          return 'retry'
        }
        return 'uncertain'
      }
    }finally{busy=false}
  }
}

export function startReminder(db){
  const thread=process.env.LEAD_WAKE_THREAD,dir=process.env.LEAD_DIR
  if(!thread)return
  if(!dir||!/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(thread)){
    console.error('Invalid idle reminder target. Check lead-slack pending.')
    return
  }
  const tick=reminder(db,async()=>await idle()&&running(thread,dir),
    text=>promisify(execFile)(codex,['queue','-p',lead,'--thread',thread,'--message',text],{cwd:dir,timeout:15000}))
  console.log('Idle inbox reminder enabled')
  let last
  return ()=>tick().then(result=>{
    if(result&&(result!=='held'||last!==result))console.log('Idle inbox reminder:',result)
    last=result
    return result
  }).catch(()=>console.error('Idle notification failed. Check lead-slack pending.'))
}
