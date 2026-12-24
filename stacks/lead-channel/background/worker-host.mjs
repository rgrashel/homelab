// The reader is the only side with network access. An ephemeral App Server
// receives one number and one verified state. No raw event or run body crosses.
import {spawn} from 'node:child_process'
import {realpathSync} from 'node:fs'
import os from 'node:os'
import {createInterface} from 'node:readline'

export function workerArgs(image,user) {
  if(!/^node@sha256:[a-f0-9]{64}$/.test(image)||!/^\d+:\d+$/.test(user))throw Error('worker config')
  const dir=import.meta.dirname
  return ['run','--pull=never','--rm','--init','-i','--network','none','--read-only',
    '--label','lead-status=lab-lead','--cap-drop','ALL','--security-opt','no-new-privileges',
    '--pids-limit','160','--memory','768m','--tmpfs','/tmp:rw,exec,nosuid,mode=1777,size=160m',
    '--user',user,'-e','HOME=/tmp/worker','-e','CODEX_HOME=/tmp/worker/.codex',
    '-v',realpathSync(os.homedir()+'/.local/bin/codex')+':/usr/local/bin/codex:ro',
    '-v',dir+'/worker-client.mjs:/worker-client.mjs:ro','-v',dir+'/worker.toml:/worker.toml:ro',
    '--entrypoint','node',image,'/worker-client.mjs']
}

export async function readState(run,request=fetch){
  if(!Number.isSafeInteger(run)||run<1)throw Error('invalid run')
  const reply=await request('https://gc2.lab.shirelto.com/api/runs/'+run,{
    redirect:'error',signal:AbortSignal.timeout(8000)})
  if(!reply.ok)throw Error('run unavailable')
  const {id,state}=await reply.json()
  if(id!==run||typeof state!=='string'||!/^[A-Z][A-Z_]{0,39}$/.test(state))throw Error('invalid run response')
  return state
}

export async function infer(payload,key,request=fetch){
  if(payload.model!=='deepseek-v4.1-flash'||payload.stream!==true||payload.store!==false||
    !Array.isArray(payload.input)||payload.input.some(i=>i.role==='user'||i.type==='additional_tools')||
    !Array.isArray(payload.tools)||payload.tools.some(t=>t.type!=='function')||
    payload.tools.map(t=>t.name).sort().join(',')!=='read_assigned,verify_run')throw Error('model scope')
  // Forward only the protocol fields. The model cannot choose a provider, URL,
  // credential, webhook or a stored thread through additional request options.
  const {model,stream,store,input,tools,instructions,reasoning}=payload
  const response=await request('https://llm.lab.shirelto.com/v1/responses',{
    method:'POST',headers:{authorization:'Bearer '+key,'content-type':'application/json'},
    body:JSON.stringify({model,stream,store,input,tools,instructions,reasoning,parallel_tool_calls:false}),
    redirect:'error',signal:AbortSignal.timeout(30000)})
  if(!response.ok)throw Error('model HTTP '+response.status)
  const data=Buffer.from(await response.arrayBuffer())
  if(data.length>1500000||data.includes(key))throw Error('invalid model response')
  return data.toString('base64')
}

// Fail closed on out-of-order, extra or mismatched requests. Only the checked
// API value can leave this function, even when the model writes other text.
export async function exchange(run,lines,send,model,lookup){
  let assigned=false, checked, done=false, queries=0
  for await(const line of lines){
    if(done||line.length>160000)throw Error('protocol')
    const {type,payload}=JSON.parse(line)
    if(type==='inference'&&++queries<=5){
      send(await model(payload))
    }else if(type==='read_assigned'&&!assigned&&queries&&JSON.stringify(payload)==='{}'){
      assigned=true
      send({operation:'run_status',run})
    }else if(type==='verify_run'&&assigned&&!checked&&payload?.run===run&&Object.keys(payload).length===1){
      checked=await lookup(run)
      send({id:run,state:checked})
    }else if(type==='result'&&checked&&payload===checked){
      done=true
    }else throw Error('worker protocol or result')
  }
  if(!done)throw Error('worker incomplete')
  return checked
}

export async function runWorker(run,{image,user,key}){
  const child=spawn('docker',workerArgs(image,user),{stdio:['pipe','pipe','ignore'],timeout:105000})
  const closed=new Promise(resolve=>{
    child.on('error',()=>resolve(false))
    child.on('close',code=>resolve(code===0))
  })
  child.stdin.on('error',()=>{}) // A closed pipe also invalidates the exchange.
  const lines=createInterface({input:child.stdout})
  try{
    const state=await exchange(run,lines,body=>child.stdin.write(JSON.stringify(body)+'\n'),
      payload=>infer(payload,key),readState)
    if(!await closed)throw Error('worker failed')
    return state
  }finally{
    lines.close()
    child.stdin.end()
    await closed
  }
}
