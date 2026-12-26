// One service owns the Slack connection. MCP clients can come and go.
import {spawn} from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import net from 'node:net'
import {createInterface} from 'node:readline'
import {setTimeout as delay} from 'node:timers/promises'
import {classify} from './reader.mjs'
import {inbox} from './dispatch.mjs'
import {lead,state,database} from './profile.mjs'
import {startWorker,statusRequest} from './status-worker.mjs'
import {startReminder} from './reminder.mjs'

process.umask(0o077)
const home=os.homedir()
const spool=home+'/.local/state/lead-channel/'+lead+'-inbox'
const key=fs.readFileSync(home+'/.config/lead-channel/'+lead+'.litellm-key','utf8').trim()
if (!key || !process.env.RUNTIME_DIRECTORY) throw Error('Missing reader configuration')
for (const dir of [state,spool,state+'/archive'])fs.mkdirSync(dir,{recursive:true,mode:0o700})
const bridge=spawn(home+'/.local/bin/lead-bridge-codex',[lead,'--background'],{stdio:['pipe','pipe','inherit']})
bridge.on('exit',()=>process.exit(1))
bridge.stdin.on('error',()=>process.exit(1))
const calls=new Map()
let sequence=0
function rpc(method,params={}) {
  return new Promise((resolve,reject)=>{
    const id=++sequence
    const timer=setTimeout(()=>{calls.delete(id);reject(Error('Bridge timeout'))},60000)
    calls.set(id,msg=>{clearTimeout(timer);resolve(msg)})
    bridge.stdin.write(JSON.stringify({jsonrpc:'2.0',method,id,params})+'\n')
  })
}
createInterface({input:bridge.stdout}).on('line',line=>{
  const msg=JSON.parse(line)
  calls.get(msg.id)?.(msg)
  calls.delete(msg.id)
})
async function slack(name,args){
  const {result}=await rpc('tools/call',{name,arguments:args})
  if(!result||result.isError)throw Error('Bridge action failed')
  return name==='reply'?result.content[0].text.match(/post (\d+\.\d+)/)?.[1]:'ok'
}
const db=inbox(database,event=>classify(key,event),slack,process.env.LEAD_RUN_WORKER==='1'?statusRequest:null)
const checkWork=startWorker(db)
const remind=startReminder(db)
let nextCheck=0
const hello=await rpc('initialize',{clientInfo:{name:'lead-slack',version:'1'}})
if(!hello.result)throw Error('Bridge initialization failed')
bridge.stdin.write('{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
const server=net.createServer(socket=>{
  socket.on('error',()=>socket.destroy())
  createInterface({input:socket}).on('error',()=>socket.destroy()).on('line',async line=>{
    let id=null
    try{
      const msg=JSON.parse(line)
      if(msg.id===undefined)return
      id=msg.id
      if(msg.method==='lead/answer'){
        const post=await db.answer(msg.params.id,msg.params.text)
        socket.write(JSON.stringify({jsonrpc:'2.0',result:{post},id})+'\n')
        return
      }
      if(msg.method==='lead/done'||msg.method==='lead/confirm'){
        const change=msg.method==='lead/done'?db.complete:db.confirm
        const result=change(msg.params.id,msg.params.value)
        socket.write(JSON.stringify({jsonrpc:'2.0',result,id})+'\n')
        return
      }
      if(!['initialize','ping','tools/list','tools/call'].includes(msg.method)) throw Error()
      const result=await rpc(msg.method,msg.params)
      socket.write(JSON.stringify({...result,id})+'\n')
    }catch{
      socket.write(JSON.stringify({jsonrpc:'2.0',id,error:{code:-32603,message:'Bridge unavailable, verify delivery before retrying'}})+'\n')
    }
  })
})
server.listen(process.env.RUNTIME_DIRECTORY+'/mcp.sock')
process.on('SIGTERM',()=>{
  server.close()
  bridge.stdin.end()
})
console.log('Ready for Slack MCP clients')
let retry=1000
for(;;){
  const bad=db.ingest(spool,state+'/archive')
  const failed=await db.drain()
  if((checkWork||remind)&&Date.now()>=nextCheck){
    nextCheck=Date.now()+5000
    void checkWork?.()
    void remind?.()
  }
  if(bad||failed.length){
    console.error('Malformed events:',bad,'deliveries needing review:',failed.length)
    retry=Math.min(30000,retry*2)
  }else retry=1000
  await delay(retry)
}
