#!/usr/bin/env node
// Slack events into a Codex lead session (Rick 2026-12-20: Codex as shirelto-lead with our Slack bridge).
// Started by Codex itself as an MCP server of the lead's profile (codex -p <lead>), so it lives exactly as long as that
// Codex session. It has no tools and no Slack token: it only watches LEAD_INBOX, where the bridge (slack-channel.mjs with
// LEAD_INBOX set) writes one file per event, and hands each one, oldest first, to `codex queue --thread <this session>`.
// Codex runs a queued message as soon as the session is idle (tested 2026-12-20 on 0.179.0: live in an open window,
// and in order when it arrived mid-turn).
// This session's id: the Codex process above us keeps its rollout file (~/.codex/sessions/…/rollout-…-<uuid>.jsonl)
// open; it is read again every round, so /new or a resume in the same window follows along.
// Logs (no message text): ~/.local/state/lead-channel/<lead>-codex-inbox.log
import { execFile } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const LEAD = process.env.LEAD_NAME || 'lead'
const INBOX = process.env.LEAD_INBOX
const CODEX = process.env.CODEX_BIN || path.join(os.homedir(), '.local/bin/codex')
const MAX_AGE_MS = 3600e3   // an event older than this (left from an earlier session) is dropped, not delivered
const LOG = path.join(os.homedir(), '.local/state/lead-channel', `${LEAD}-codex-inbox.log`)
fs.mkdirSync(path.dirname(LOG), { recursive: true })
const log = (...a) => fs.appendFileSync(LOG, `${new Date().toISOString()} ${a.join(' ')}\n`)
if (!INBOX) { log('LEAD_INBOX is not set; exiting'); process.exit(2) }
fs.mkdirSync(INBOX, { recursive: true, mode: 0o700 })

// ---------------------------------------------------------------- minimal MCP server (no tools) ---------
const send = m => process.stdout.write(JSON.stringify({ jsonrpc: '2.0', ...m }) + '\n')
let buf = ''
process.stdin.setEncoding('utf8')
process.stdin.on('data', d => {
  buf += d
  for (let i; (i = buf.indexOf('\n')) >= 0;) {
    const line = buf.slice(0, i).trim(); buf = buf.slice(i + 1)
    let m; try { m = JSON.parse(line) } catch { continue }
    if (m.method === 'initialize') send({ id: m.id, result: { protocolVersion: m.params?.protocolVersion || '2025-06-18',
      capabilities: { tools: {} }, serverInfo: { name: 'slack-inbox', version: '0.1.0' } } })
    else if (m.method === 'tools/list') send({ id: m.id, result: { tools: [] } })
    else if (m.id !== undefined && m.method) send({ id: m.id, result: {} })
  }
})
process.stdin.on('end', () => { log('stdio closed; exiting'); process.exit(0) })

// ---------------------------------------------------------------- which session are we in ---------------
const ROLLOUT = /\/sessions\/.*rollout-.*-([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.jsonl$/
function threadId() {
  for (let pid = process.ppid, n = 0; pid > 1 && n < 6; n++) {
    let fds = []; try { fds = fs.readdirSync(`/proc/${pid}/fd`) } catch {}
    for (const fd of fds) { let t = ''; try { t = fs.readlinkSync(`/proc/${pid}/fd/${fd}`) } catch {}; const m = ROLLOUT.exec(t); if (m) return m[1] }
    try { pid = +fs.readFileSync(`/proc/${pid}/stat`, 'utf8').replace(/^.*\) /, '').split(' ')[1] } catch { break }
  }
  return null
}

// ---------------------------------------------------------------- deliver ---------------------------------
let busy = false, lastTid = null, waitingLogged = false
const queue = (tid, text) => new Promise((ok, no) =>
  execFile(CODEX, ['queue', '--thread', tid, '--message', text], { timeout: 30e3 }, (e, out, err) => (e ? no(new Error((err || e.message).trim().slice(0, 300))) : ok())))
async function round() {
  if (busy) return
  busy = true
  try {
    const files = fs.readdirSync(INBOX).filter(f => f.endsWith('.msg')).sort()
    if (!files.length) return
    const tid = threadId()
    if (!tid) { if (!waitingLogged) log(`${files.length} event(s) waiting: no session file yet (send the session a first message)`); waitingLogged = true; return }
    waitingLogged = false
    if (tid !== lastTid) { log(`session ${tid}`); lastTid = tid }
    for (const f of files) {
      const p = path.join(INBOX, f)
      if (Date.now() - fs.statSync(p).mtimeMs > MAX_AGE_MS) { fs.rmSync(p); log(`dropped stale ${f}`); continue }
      await queue(tid, fs.readFileSync(p, 'utf8'))
      fs.rmSync(p)
      log(`queued ${f} -> ${tid}`)
    }
  } catch (e) { log(`round FAILED: ${e.message}`) } finally { busy = false }
}
log(`started; inbox ${INBOX}`)
setInterval(round, 1000)
