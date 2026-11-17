// loop-command.mjs   Answers Slack's /loop with the Ground Control board (homelab stack loop-command).
// Rick 2026-11-17 (DM): a slash command showing the board's in-progress items. The board is ground-control-lead's
// gc-board-web on this machine; its JSON view (GET 127.0.0.1:8765/cards.json, ground-control #2411) is built in the same
// pass as the /board page, so Slack shows what the page shows. No model, no GitHub reads, no lead session is woken.
// The "loop" Slack app talks to us over Socket Mode (no public endpoint). Node built-ins only (fetch, WebSocket).
//   /loop          waiting on Rick + every column, Queued included, per repository (Rick 2026-11-17: default = all)
//   /loop active   the same without the Queued column
//   /loop public   post the answer in the channel instead of only to the caller (combines with "active")
// Env: LOOP_ENV_FILE (SLACK_APP_TOKEN=xapp-…), BOARD_URL (default http://127.0.0.1:8765/cards.json), LOOP_LOG.
import { readFileSync, appendFileSync } from 'node:fs'

const env = Object.fromEntries(readFileSync(process.env.LOOP_ENV_FILE || '/run/loop.env', 'utf8')
  .split('\n').filter(l => l.includes('=')).map(l => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1).trim()]))
const APP_TOKEN = env.SLACK_APP_TOKEN
const BOARD_URL = process.env.BOARD_URL || 'http://127.0.0.1:8765/cards.json'
const BOARD_PAGE = 'https://australia-dev.tail6fa71e.ts.net/board'
const LOG = process.env.LOOP_LOG
if (!APP_TOKEN?.startsWith('xapp-')) { console.error('no SLACK_APP_TOKEN (xapp-) in the env file'); process.exit(1) }

const log = m => { const line = `${new Date().toISOString()} ${m}\n`; process.stderr.write(line); if (LOG) try { appendFileSync(LOG, line) } catch {} }
const esc = s => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
const link = (url, label) => url ? `<${url}|${esc(label)}>` : esc(label)
const num = v => '#' + String(v ?? '').replace(/^#+/, '')   // the board's issue field may already carry its #
const cut = (s, n) => { s = String(s ?? ''); return s.length > n ? s.slice(0, n - 1) + '…' : s }

async function board() {
  const ac = new AbortController(); const t = setTimeout(() => ac.abort(), 2000)   // Slack wants the answer within 3 s
  try {
    const r = await fetch(BOARD_URL, { signal: ac.signal })
    if (r.status === 503) return { wait: true }
    if (!r.ok) throw new Error(`board answered ${r.status}`)
    return await r.json()
  } finally { clearTimeout(t) }
}

function render(b, all) {
  const out = []
  if (b.error) out.push(`:warning: the board's last pass failed (${esc(cut(b.error, 200))}); showing its last good state.`)
  const w = b.waiting_on_you || []
  if (w.length) {
    out.push(`*Waiting on you (${w.length})*`)
    for (const x of w) out.push(`• ${link(x.url, `${x.repo.split('/').pop()} ${num(x.issue)}`)} ${esc(cut(x.title, 90))}` +
      (x.question ? `\n    _${esc(cut(x.question, 200))}_` : ''))
  }
  for (const r of b.repos || []) {
    const ci = r.ci ? ` · main ${esc(r.main ?? '')} ${esc(r.ci.state ?? '')}${r.ci.text ? ` (${esc(cut(r.ci.text, 80))})` : ''}` : ''
    const cols = (r.columns || []).filter(c => all || !/^queued$/i.test(c.stage) && !/^queued$/i.test(c.name))
    const n = cols.reduce((k, c) => k + (c.cards || []).length, 0)
    out.push(`\n*${esc(r.repo)}*${ci}` + (n ? '' : ` · nothing ${all ? 'on the board' : 'in progress'}`))
    for (const c of cols) {
      if (!(c.cards || []).length) continue
      out.push(`_${esc(c.name || c.stage)} (${c.cards.length})_`)
      for (const k of c.cards) out.push(`• ${link(k.url, num(k.issue))} ${esc(cut(k.title, 80))}` +
        [k.time, k.sub].filter(Boolean).map(v => ` · ${esc(cut(v, 40))}`).join(''))
    }
  }
  out.push(`\n<${BOARD_PAGE}|Open the board> · as of ${esc(b.generated_at ?? '?')}`)
  let text = out.join('\n')
  if (text.length > 3900) text = text.slice(0, 3850) + `\n… cut; <${BOARD_PAGE}|see the full board>`
  return text
}

async function answer(p) {
  const words = (p.text || '').toLowerCase().split(/\s+/).filter(Boolean)
  const all = !words.includes('active'), pub = words.includes('public')
  let text
  try {
    const b = await board()
    text = b.wait ? 'The board is still starting (no pass yet). Try again in a few seconds.' : render(b, all)
  } catch (e) {
    text = `:x: couldn't read the board (${esc(e.name === 'AbortError' ? 'no answer within 2 s' : e.message)}). <${BOARD_PAGE}|Open it directly>.`
    log(`board read failed: ${e.message}`)
  }
  return { response_type: pub ? 'in_channel' : 'ephemeral', text }
}

let backoff = 1000
async function connect() {
  let url
  try {
    const r = await (await fetch('https://slack.com/api/apps.connections.open', { method: 'POST',
      headers: { Authorization: `Bearer ${APP_TOKEN}`, 'Content-Type': 'application/x-www-form-urlencoded' } })).json()
    if (!r.ok) throw new Error(r.error); url = r.url
  } catch (e) { log(`socket open failed (${e.message}); retrying in ${backoff / 1000}s`); setTimeout(connect, backoff); backoff = Math.min(backoff * 2, 60e3); return }
  const ws = new WebSocket(url); let closed = false
  const again = why => { if (closed) return; closed = true; try { ws.close() } catch {}; log(`socket closed (${why}); reconnecting`); setTimeout(connect, backoff); backoff = Math.min(backoff * 2, 60e3) }
  ws.onclose = () => again('closed'); ws.onerror = e => again(e.message || 'error')
  ws.onmessage = async ev => {
    let m; try { m = JSON.parse(ev.data) } catch { return }
    if (m.type === 'hello') { backoff = 1000; log('socket connected'); return }
    if (m.type === 'disconnect') { again(`disconnect: ${m.reason}`); return }
    if (!m.envelope_id) return
    if (m.type !== 'slash_commands') { ws.send(JSON.stringify({ envelope_id: m.envelope_id })); return }
    const payload = await answer(m.payload || {})
    ws.send(JSON.stringify({ envelope_id: m.envelope_id, payload }))
    log(`${m.payload?.command} ${m.payload?.text || ''} by ${m.payload?.user_id} -> ${payload.response_type}, ${payload.text.length} chars`)
  }
}
connect()
