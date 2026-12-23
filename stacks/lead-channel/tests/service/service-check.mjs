import {spawn,execFileSync} from 'node:child_process'
import {once} from 'node:events'
import {setTimeout as delay} from 'node:timers/promises'
import assert from 'node:assert/strict'
import fs from 'node:fs'
const run=(args,input='')=>JSON.parse(execFileSync('node',['/app/client.mjs',...args],{input,encoding:'utf8'}))
for(let i=0;i<2;i++){
  const down=run(["mcp"],'{"id":77,"method":"ping"}\n')
  assert.equal(down.error.code,-32603)
  const proc=spawn('node',['--import','/test/service-network.mjs','/app/service.mjs'],{stdio:'inherit'})
  await delay(2300)
  const tools=run(['mcp'],'{"id":101,"method":"tools/list"}\n')
  assert.equal(tools.id,101)
  assert.deepEqual(tools.result.tools.map(t=>t.name),['reply','react','fetch_file'])
  assert.equal(run(['recent']).length,6)
  assert.deepEqual(run(['pending']).map(e=>e.id).sort(),['C1/6.1','C2/3.1','D1/2.1','D1/5.1'])
  const trace=fs.readFileSync('/tmp/trace','utf8').trim().split('\n').map(JSON.parse)
  assert.equal(trace.filter(e=>e.socket).length,i+1)
  assert.equal(trace.filter(e=>e.action).length,6)
  const posts=trace.filter(e=>e.method==='chat.postMessage').map(e=>e.args)
  assert.deepEqual(posts.map(p=>p.channel).sort(),['C1','C2','D1','D1'])
  const peer=posts.find(p=>p.channel==='C1').markdown_text
  assert(peer.startsWith('<@UR> <@UP> ')&&peer.endsWith('https://fixture.slack.com/C1/6.1'))
  const alert=posts.find(p=>p.channel==='C2').markdown_text
  assert(alert.startsWith('<@UR> ')&&alert.endsWith('https://fixture.slack.com/C2/3.1'))
  assert(!posts.some(p=>p.thread_ts))
  assert.equal(trace.filter(e=>e.method==='reactions.add'&&e.args.name==='inbox_tray').length,1)
  const reacted=(method,name)=>trace.filter(e=>e.method===method&&e.args.name===name)
    .map(e=>[e.args.channel,e.args.timestamp]).sort()
  const answered=[['C1','6.1'],['D1','2.1'],['D1','5.1']]
  assert.deepEqual(reacted('reactions.add','eyes'),answered)
  assert.deepEqual(reacted('reactions.add','white_check_mark'),answered)
  assert.deepEqual(reacted('reactions.remove','eyes'),answered)
  assert(!JSON.stringify(trace).includes('private canary'))
  proc.kill('SIGTERM')
  await once(proc,'exit')
}
console.log('PASS: deployed service and CLI, single socket, history overlap, duplicate suppression, DM, alerts, receipts, restart and retained tasks')
