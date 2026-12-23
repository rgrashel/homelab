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
  assert.equal(run(['recent']).length,4)
  assert.deepEqual(run(['pending']).map(e=>e.id).sort(),['C2/3.1','D1/2.1'])
  const trace=fs.readFileSync('/tmp/trace','utf8').trim().split('\n').map(JSON.parse)
  assert.equal(trace.filter(e=>e.socket).length,i+1)
  assert.equal(trace.filter(e=>e.action).length,4)
  assert.deepEqual(trace.filter(e=>e.method==='chat.postMessage').map(e=>e.args.channel).sort(),['C2','D1'])
  assert.equal(trace.filter(e=>e.method==='reactions.add'&&e.args.name==='inbox_tray').length,1)
  assert(!JSON.stringify(trace).includes('private canary'))
  proc.kill('SIGTERM')
  await once(proc,'exit')
}
console.log('PASS: deployed service and CLI, single socket, history overlap, duplicate suppression, DM, alerts, receipts, restart and retained tasks')
