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
  const lead=process.env.LEAD_NAME
  const instructions=run(['mcp'],'{"id":102,"method":"initialize","params":{}}\n').result.instructions
  assert.ok(instructions.includes('You are '+lead+' on The Outback.'))
  assert.ok(instructions.includes('lead-slack answer ID')&&!instructions.includes('FIRST call'))
  const ownsStop=lead==='shirelto-lead'
  const additional=ownsStop?['C2/16.1','C2/18.1']:[]
  assert.equal(run(['recent']).length,15)
  assert.equal(run(['read','C2/16.1']).owner,ownsStop?lead:null)
  assert.equal(run(['read','C2/16.1']).posted,null)
  assert.equal(run(['read','C2/17.1']).work,null)
  assert.equal(run(['read','C2/18.1']).owner,ownsStop?lead:null)
  assert.equal(run(['read','C2/18.1']).posted,null)
  assert.ok(run(['pending']).every(e=>e.owner===lead))
  assert.ok(fs.existsSync(process.env.HOME+'/.local/share/lead-channel/'+lead+'-state/tasks.sqlite'))
  if(!i){
    assert.deepEqual(run(['pending']).map(e=>e.id).sort(),['C1/13.1','C1/15.1','C1/6.1',...additional,'C2/3.1','D1/2.1','D1/5.1'])
    const before=fs.readFileSync('/tmp/trace','utf8').trim().split('\n').map(JSON.parse)
    for(const id of ['6.1','2.1','5.1','13.1','15.1']){
      const calls=before.filter(e=>e.args?.timestamp===id)
      assert.deepEqual(calls.map(e=>[e.method,e.args.name]),[['reactions.add','eyes']])
    }
    // Before any operator answer, only two direct questions, a clock request
    // and two urgent escalations should have generated text.
    assert.equal(before.filter(e=>e.method==='chat.postMessage').length,5)
    assert.equal(run(['read','C1/14.1']).posted,null)
    assert.equal(run(['read','C1/13.1']).posted,null)
    assert.equal(run(['read','C1/15.1']).posted,null)
    assert.ok(run(['answer','D1/5.1'],'@rgrashel Verified after the outage.').post)
    assert.equal(run(['done','C1/13.1','Sender uploaded the files and withdrew the request.']),1)
    for(let n=0;n<16 && run(['read','C1/13.1']).state!=='processed';n++)await delay(100)
  }
  assert.deepEqual(run(['pending']).map(e=>e.id).sort(),['C1/15.1','C1/6.1',...additional,'C2/3.1','D1/2.1'])
  assert.equal(run(['read','C1/13.1']).work,'done')
  assert.equal(run(['read','C1/13.1']).posted,null)
  assert.equal(run(['read','D1/5.1']).work,'done')
  for(const id of ['D1/10.1','D1/11.1','C1/12.1']){
    const item=run(['read',id])
    assert.equal(item.work,'done')
    assert(item.evidence.endsWith(item.posted))
  }
  const trace=fs.readFileSync('/tmp/trace','utf8').trim().split('\n').map(JSON.parse)
  assert.equal(trace.filter(e=>e.socket).length,i+1)
  assert.equal(trace.filter(e=>e.action).length,13)
  const posts=trace.filter(e=>e.method==='chat.postMessage').map(e=>e.args)
  assert.deepEqual(posts.map(p=>p.channel).sort(),['C1','C1','C2','D1','D1','D1'])
  assert.equal(posts.filter(p=>p.channel==='D1'&&p.markdown_text==='<@UR> A private answer.').length,1)
  assert.equal(posts.filter(p=>p.channel==='D1'&&/C[DS]T \(.* UTC\)/.test(p.markdown_text)).length,1)
  assert.equal(posts.filter(p=>p.channel==='C1'&&p.markdown_text==='FYI: <@UP> The result is 533.').length,1)
  assert.equal(posts.filter(p=>p.channel==='D1'&&p.markdown_text.includes('Verified after')).length,1)
  assert(!posts.some(p=>p.channel!=='D1'&&p.markdown_text.includes('private')))
  const peer=posts.find(p=>p.channel==='C1'&&p.markdown_text.startsWith('<@UR>')).markdown_text
  assert(peer.startsWith('<@UR> <@UP> ')&&peer.endsWith('https://fixture.slack.com/C1/6.1'))
  const alert=posts.find(p=>p.channel==='C2').markdown_text
  assert(alert.startsWith('<@UR> ')&&alert.endsWith('https://fixture.slack.com/C2/3.1'))
  assert(!posts.some(p=>p.thread_ts))
  assert.deepEqual(trace.filter(e=>e.method==='reactions.add'&&e.args.name==='inbox_tray')
    .map(e=>e.args.timestamp).sort(),['1.1','14.1'])
  const reacted=(method,name)=>trace.filter(e=>e.method===method&&e.args.name===name)
    .map(e=>[e.args.channel,e.args.timestamp]).sort()
  const answered=[['C1','12.1'],['C1','13.1'],['D1','10.1'],['D1','11.1'],['D1','5.1']]
  assert.deepEqual(reacted('reactions.add','eyes'),[...answered,['C1','6.1'],['C1','15.1'],['D1','2.1']].sort())
  assert.deepEqual(reacted('reactions.add','white_check_mark'),answered)
  assert.deepEqual(reacted('reactions.remove','eyes'),answered)
  assert(!JSON.stringify(trace).includes('private canary'))
  proc.kill('SIGTERM')
  await once(proc,'exit')
}
console.log('PASS: deployed service and CLI, single socket, history overlap, duplicate suppression, DM, alerts, receipts, restart and retained tasks')
