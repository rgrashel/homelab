// Run with node tests/reminders.mjs. No Slack network, real tokens or Codex sessions.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import { once } from 'node:events'
import path from 'node:path'
import os from 'node:os'
import { PassThrough } from 'node:stream'
import { spawn, spawnSync } from 'node:child_process'
import { setImmediate as settle, setTimeout as delay } from 'node:timers/promises'

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'lead-reminders-'))
const inbox = path.join(root, 'inbox')
const lead = 'shirelto-lead'
const tid = '11111111-1111-1111-1111-111111111111'
const legacy = '<channel source="slack" channel_id="C1" channel="leads" post_id="1.1" user="bridge" kind="reminder">\nold reminder\n</channel>'
const files = () => fs.readdirSync(inbox).filter(f => f.endsWith('.msg')).sort()
const read = f => fs.readFileSync(path.join(inbox, f), 'utf8')
const env = {
  HOME: root, PATH: process.env.PATH, LEAD_NAME: lead, LEAD_INBOX: inbox,
  LEAD_FILES_DIR: path.join(root,'files'), LEAD_LOG: path.join(root,'bridge.log'),
  SLACK_ALLOWED_USERS: 'rgrashel', SLACK_ALERT_USERS: 'watcher', SLACK_PEERS: 'ground-control-lead'
}

async function bridge(codex) {
  const input = new PassThrough()
  Object.defineProperty(process, 'stdin', { value: input })
  const out = [], posts = []
  process.stdout.write = line => { out.push(JSON.parse(line)); return true }
  let now = 1797968892742, socket, tick, lookup
  Date.now = () => now
  globalThis.setInterval = (fn, ms) => { if (ms === 30000) tick = fn; return { unref() {} } }
  globalThis.WebSocket = class { constructor() { socket = this } }
  globalThis.fetch = async (url, opts) => {
    const method = new URL(url).pathname.split('/').pop()
    const args = opts.body && JSON.parse(opts.body)
    const res = fields => ({ json: async () => ({ ok: true, ...fields }) })
    if (method === 'auth.test') return res({user_id:'UB'})
    if (method === 'users.list') return res({members:[
      {id:'UB',name:lead,is_bot:true}, {id:'UR',name:'rgrashel'},
      {id:'UP',name:'ground-control-lead',is_bot:true}, {id:'UA',name:'watcher',is_bot:true}
    ]})
    if (method === 'apps.connections.open') return res({url:'mock'})
    if (method === 'conversations.info') return res({channel:{name:'leads'}})
    if (method === 'chat.getPermalink' && lookup) await lookup
    if (method === 'chat.postMessage') { posts.push(args); return res({ts:'9.9'}) }
    if (method === 'reactions.add' && args.timestamp === '2.2') return res({ok:false,error:'already_reacted'})
    return res({})
  }
  const creds = path.join(root,'test.env')
  fs.writeFileSync(creds,'SLACK_BOT_TOKEN=test\nSLACK_APP_TOKEN=test\n')
  Object.assign(process.env, env, {LEAD_ENV_FILE:creds, LEAD_INBOX:codex ? inbox : ''})
  await import('../slack-channel.mjs')
  await settle()
  const emit = async event => {
    socket.onmessage({data:JSON.stringify({type:'events_api', payload:{event}})})
    await settle()
  }
  const peer = (ts,channel='C1') => emit({type:'message',user:'UP',channel,ts,text:'<@UB> check this'})
  const call = async (name, post_id) => {
    input.write(JSON.stringify({id:1,method:'tools/call',params:{name,arguments:{channel_id:'C1',post_id,text:'ok'}}})+'\n')
    await settle()
    return out.at(-1).result.content.map(c=>c.text)
  }
  input.write('{"method":"notifications/initialized"}\n')
  await peer('1.1')
  now += 10 * 60000
  await tick()
  if (!codex) {
    assert.deepEqual(out.map(m=>m.params.meta.kind), ['peer','reminder'])
    return
  }
  assert.equal(files().length,1)
  now += 6 * 60000
  assert.deepEqual(await call('react','1.1'), ['reacted'])
  await peer('2.2')
  await peer('3.3')
  await peer('4.4','C2')
  now += 10 * 60000
  await tick()
  const result = await call('react','2.2')
  assert.equal(result[0],'already reacted')
  assert.match(result[1], /min: 1\./)
  assert.deepEqual(await call('react','2.2'), ['already reacted'])
  await peer('3.4')
  now += 10 * 60000
  await call('reply')
  assert.deepEqual(await call('react','1.1'), ['reacted'])
  now += 10 * 60000
  await tick()
  assert.deepEqual(posts.map(p=>p.channel),['C1','C2'])
  assert.match(posts[1].markdown_text,/4\.4/)
  await peer('5.5')
  now += 20 * 60000
  let release
  lookup = new Promise(resolve => { release = resolve })
  const warning = tick()
  await settle()
  await call('react','5.5')
  release()
  await warning
  assert.equal(posts.length,2)
  await emit({type:'message',user:'UR',channel:'D1',channel_type:'im',ts:'6.6',text:legacy})
  await emit({type:'message',user:'UA',channel:'C3',ts:'7.7',text:'alert'})
  await emit({type:'message',user:'UR',channel:'C1',ts:'8.8',text:'<@UB> request'})
  await emit({type:'message',user:'UR',channel:'C1',ts:'8.9',text:'<!here> update'})
  await emit({type:'message',user:'UR',channel:'C1',ts:'9.0',thread_ts:'8.8',text:'follow-up'})
  await emit({type:'reaction_added',user:'UP',item_user:'UB',reaction:'eyes',item:{type:'message',channel:'C1',ts:'9.9'}})
  assert.deepEqual(files().map(f=>read(f).match(/kind="([^"]+)"/)[1]),
    ['peer','peer','peer','peer','peer','peer','dm','alert','mention','all','thread'])
}

async function deliver() {
  // The real reader discovers the synthetic rollout held by this parent.
  fs.mkdirSync(path.join(root,'sessions'))
  const fd = fs.openSync(path.join(root,'sessions','rollout-test-'+tid+'.jsonl'),'w+')
  fs.writeSync(fd, JSON.stringify({type:'session_meta',payload:{id:tid}})+'\n')
  const expected = files().map(read)
  fs.writeFileSync(path.join(inbox,'0000.msg'),legacy)
  const cli = path.join(root,'fake-codex')
  fs.writeFileSync(cli,'#!/bin/sh\nprintf "%s\\0" "$1" "$2" "$3" "$4" "$5" >> "$HOME/received"\n',{mode:0o700})
  const child = spawn(process.execPath,[path.join(import.meta.dirname,'../files/codex-inbox.mjs')],
    {env:{...env,CODEX_BIN:cli},stdio:['pipe','ignore','inherit']})
  const stopped = once(child, 'close')
  try {
    for (let i=0; i<60 && files().length; i++) await delay(100)
    assert.equal(files().length,0)
    const got = fs.readFileSync(path.join(root,'received'),'utf8').split('\0')
    assert.deepEqual(got,[...expected.flatMap(text=>['queue','--thread',tid,'--message',text]),''])
  } finally {
    child.stdin.end()
    const [status] = await stopped
    fs.closeSync(fd)
    assert.equal(status, 0)
  }
}

try {
  if (process.argv[2] === 'claude') await bridge(false)
  else {
    const run = spawnSync(process.execPath,[import.meta.filename,'claude'],{env,stdio:'inherit',timeout:5000})
    assert.equal(run.status,0)
    await bridge(true)
    await deliver()
    process.stderr.write('PASS: delayed receipts, duplicate, reply, warning race, routing, legacy spool, Claude reminder\n')
  }
} finally {
  fs.rmSync(root,{recursive:true,force:true})
}
