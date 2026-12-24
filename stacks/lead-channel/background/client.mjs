// One local connection per request. Survives service restarts without replaying writes.
import net from 'node:net'
import {createInterface} from 'node:readline'
import {lead,database} from './profile.mjs'
import fs from 'node:fs'
import {inbox} from './dispatch.mjs'
const [command='mcp',id,...args]=process.argv.slice(2)
function request(msg){
  return new Promise((resolve,reject)=>{
    const socket=net.createConnection('/run/user/'+process.getuid()+'/lead-slack-'+lead+'/mcp.sock')
    socket.setTimeout(65000,()=>socket.destroy())
    socket.on('connect',()=>socket.write(JSON.stringify(msg)+'\n'))
    socket.on('error',reject)
    socket.on('close',()=>reject(Error('Bridge closed')))
    createInterface({input:socket}).on('error',reject).once('line',line=>{resolve(line);socket.end()})
  })
}
if(command==='mcp'){
  for await(const line of createInterface({input:process.stdin})){
    const msg=JSON.parse(line)
    if(msg.id===undefined)continue
    if(msg.method?.startsWith('lead/')){
      console.log(JSON.stringify({jsonrpc:'2.0',id:msg.id,error:{code:-32601,message:'Unknown method'}}))
      continue
    }
    request(msg).then(r=>console.log(r)).catch(()=>console.log(JSON.stringify({
      jsonrpc:'2.0',id:msg.id,error:{code:-32603,message:'Slack service unavailable. Check delivery before retry.'}
    })))
  }
}else if(command==='answer'){
  const text=fs.readFileSync(0,'utf8').trim()
  if(!id||!text)throw Error('Provide the request ID and reply on stdin')
  const r=JSON.parse(await request({jsonrpc:'2.0',id:1,method:'lead/answer',params:{id,text}}))
  if(!r.result?.post)throw Error('No confirmation. Check the original and Slack before retrying.')
  console.log(JSON.stringify(r.result))
}else if(command==='done'||command==='confirm'){
  // The workspace-write profile has read access to the register. Only the
  // service needs write access to its state directory.
  const r=JSON.parse(await request({jsonrpc:'2.0',id:1,method:'lead/'+command,params:{id,value:args.join(' ')}}))
  if(!r.result)throw Error('No change confirmed. Check the original request.')
  console.log(JSON.stringify(r.result))
}else if(command==='call'){
  const a=JSON.parse(fs.readFileSync(0,'utf8'))
  console.log(await request({jsonrpc:'2.0',id:1,method:'tools/call',params:{name:id,arguments:a}}))
}else{
  if(!fs.existsSync(database))throw Error('Reader has not started')
  const db=inbox(database)
  let result
  switch(command){
    case 'pending':result=db.pending();break
    case 'recent':result=db.recent();break
    case 'read':result=db.get(id);break
    default:throw Error('Use pending, recent, read ID, answer ID with text on stdin, done ID evidence, confirm ID ts, or call TOOL with JSON on stdin')
  }
  db.close()
  if(!result)process.exitCode=1
  console.log(JSON.stringify(result))
}
