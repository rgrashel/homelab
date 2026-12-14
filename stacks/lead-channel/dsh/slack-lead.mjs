#!/usr/bin/env node
// Slack for a lead that runs on the DeepSeek Harness (dsh) (homelab stack lead-channel; Rick 2026-11-25: ui-design-lead,
// "All leads should have the same pattern and convention"). Same rules, event kinds and 👀/✅ receipts as the Claude bridge
// (../slack-channel.mjs). Two modes:
//   listen  Slack Socket Mode listener (systemd lead-inbox@<lead>): classifies Rick's and the other leads' messages, marks
//           writes each one as a file into <state>/inbox (👀 is the lead's own read receipt, via the react tool). dsh's plugin slack-inbox.js hands them to the lead's
//           Session (followup when idle, steer while it works).
//   mcp     the `slack` MCP server (stdio) dsh starts from the lead's patch: `reply` and `fetch_file`, straight to the Slack
//           Web API; a reply flips the 👀 in that channel to ✅.
// Node 22+ built-ins only.
//
// Environment: LEAD_NAME (required), LEAD_ENV_FILE (SLACK_BOT_TOKEN, SLACK_APP_TOKEN; default ~/.config/lead-channel/<lead>.env),
// LEAD_STATE (default ~/.local/state/lead-channel/<lead>-inbox: inbox/, claimed/, inflight/, logs), LEAD_FILES_DIR (default
// ~/.local/share/lead-channel/files/<lead>), SLACK_ALLOWED_USERS (rgrashel), SLACK_PEERS, SLACK_ALERT_USERS (watcher),
// STUCK_MINUTES (listener: tell Rick when a message sits unread this long; default 10, 0 = off).
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import readline from 'node:readline'

const mode = process.argv[2]
const die = m => { process.stderr.write(`slack-lead: ${m}\n`); process.exit(2) }
if (mode !== 'listen' && mode !== 'mcp') die('usage: slack-lead.mjs listen|mcp')

const LEAD = process.env.LEAD_NAME || die('LEAD_NAME is required')
const envFile = process.env.LEAD_ENV_FILE || path.join(os.homedir(), '.config/lead-channel', `${LEAD}.env`)
const envText = fs.readFileSync(envFile, 'utf8')
const BOT_TOKEN = (envText.match(/^SLACK_BOT_TOKEN=(.+)$/m) || [])[1]?.trim() || die('SLACK_BOT_TOKEN missing')
const APP_TOKEN = (envText.match(/^SLACK_APP_TOKEN=(.+)$/m) || [])[1]?.trim()

const list = (v, d) => (v || d).split(',').map(s => s.trim()).filter(Boolean)
const ALLOWED_NAMES = list(process.env.SLACK_ALLOWED_USERS, 'rgrashel')
const ALERT_NAMES = list(process.env.SLACK_ALERT_USERS, 'watcher')
const PEER_NAMES = list(process.env.SLACK_PEERS, 'lab-lead,ground-control-lead,shirelto-lead,ui-design-lead,dev-lead').filter(s => s !== LEAD)

const STATE = process.env.LEAD_STATE || path.join(os.homedir(), '.local/state/lead-channel', `${LEAD}-inbox`)
const INBOX = path.join(STATE, 'inbox')
const CLAIMED = path.join(STATE, 'claimed')
const INFLIGHT = path.join(STATE, 'inflight')
// Unanswered watch (Rick 2026-11-27), as in ../slack-channel.mjs: one file per event that must be answered, removed by the
// lead's react (👀 or 📥) or a reply in its channel; the listener reminds at REMIND_MIN and warns in the channel at WARN_MIN.
const UNANSWERED = path.join(STATE, 'unanswered')
const REMIND_MIN = 10, WARN_MIN = 20
const LOG = path.join(STATE, `${mode}.log`)
const DIR_CACHE = path.join(STATE, 'slack-users.json')
const FILES = process.env.LEAD_FILES_DIR || path.join(os.homedir(), '.local/share/lead-channel/files', LEAD)
for (const d of [INBOX, CLAIMED, INFLIGHT, UNANSWERED, path.join(FILES, 'in'), path.join(FILES, 'out')]) fs.mkdirSync(d, { recursive: true })

const log = (...a) => { try { fs.appendFileSync(LOG, `${new Date().toISOString()} ${a.join(' ')}\n`) } catch {} }
const esc = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
const names = n => new RegExp(`(^|[^\\w-])@${esc(n)}(?![\\w-])`)
const ALL_RE = /(^|[^\w@])@(all|channel|here|everyone)\b/
const xmlAttr = v => String(v).replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

// ---------------------------------------------------------------- Slack Web API ---------------------
async function call(method, args, token, get) {
  for (let i = 0; ; i++) {
    const r = get
      ? await fetch(`https://slack.com/api/${method}?${new URLSearchParams(args)}`, { headers: { Authorization: `Bearer ${token}` } })
      : await fetch(`https://slack.com/api/${method}`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json; charset=utf-8' },
        body: JSON.stringify(args),
      })
    if (r.status === 429 && i < 4) { await new Promise(s => setTimeout(s, 1000 * (+r.headers.get('retry-after') || 2))); continue }
    const d = await r.json().catch(() => ({ ok: false, error: `http ${r.status}` }))
    if (!d.ok) throw new Error(`${method}: ${d.error}`)
    return d
  }
}
const api = (method, args = {}, token = BOT_TOKEN) => call(method, args, token, false)
const apiGet = (method, args = {}) => call(method, args, BOT_TOKEN, true)
const react = (channel, timestamp, name, remove = false) =>
  api(remove ? 'reactions.remove' : 'reactions.add', { channel, timestamp, name }).catch(() => {})

let BOT
const ALLOWED = new Map(), PEERS = new Map(), ALERTERS = new Map(), BOT_IDS = new Map(), USERNAME = new Map()

async function directory(fresh) {
  if (!fresh) { try { return JSON.parse(fs.readFileSync(DIR_CACHE, 'utf8')) } catch {} }
  const users = []
  for (let cursor = ''; ;) {
    const d = await apiGet('users.list', { limit: 200, ...(cursor ? { cursor } : {}) })
    users.push(...d.members)
    cursor = d.response_metadata?.next_cursor
    if (!cursor) break
  }
  const slim = users.map(u => ({ id: u.id, name: u.name, real_name: u.real_name, deleted: u.deleted, is_bot: u.is_bot,
    profile: { bot_id: u.profile?.bot_id, real_name: u.profile?.real_name } }))
  try { fs.writeFileSync(DIR_CACHE, JSON.stringify(slim)) } catch {}
  return slim
}

async function login(fresh) {
  BOT = (await api('auth.test')).user_id
  let users
  try { users = await directory(fresh) } catch (e) { log(`users.list failed (${e.message}); using the saved list`); users = await directory(false) }
  const label = u => u.is_bot ? (u.real_name || u.profile?.real_name || u.name) : u.name
  for (const u of users.filter(u => !u.deleted)) {
    USERNAME.set(u.id, label(u))
    if (u.is_bot && u.profile?.bot_id) BOT_IDS.set(u.profile.bot_id, u.id)
    if (!u.is_bot && ALLOWED_NAMES.includes(u.name)) ALLOWED.set(u.id, u.name)
    if (u.is_bot && PEER_NAMES.includes(label(u))) PEERS.set(u.id, label(u))
    if (u.is_bot && ALERT_NAMES.some(n => n === label(u) || n === u.name)) ALERTERS.set(u.id, label(u))
  }
  if (USERNAME.get(BOT) !== LEAD) die(`token belongs to ${USERNAME.get(BOT)}, not ${LEAD}`)
  if (!ALLOWED.size) die('no allowed users found')
}

const ID_OF = n => [...USERNAME].find(([, v]) => v === n)?.[0]
const render = (t = '') => t.replace(/<@([UW][A-Z0-9]+)(?:\|[^>]*)?>/g, (_, id) => `@${USERNAME.get(id) || id}`)
  .replace(/<!(channel|here|everyone)(?:\|[^>]*)?>/g, '@$1')
  .replace(/<!subteam\^[A-Z0-9]+\|?([^>]*)>/g, '$1')
  .replace(/<(https?:[^|>]+)\|([^>]+)>/g, '$2 ($1)')
  .replace(/<(https?:[^>]+)>/g, '$1')
  .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&')

// Receipts shared by the two processes: one file per message marked 👀, named <channel>_<ts>, holding its kind.
const inflightAdd = (channel, ts, kind) => { try { fs.writeFileSync(path.join(INFLIGHT, `${channel}_${ts}`), kind) } catch {} }

if (mode === 'listen') runListener()
else runMcp()

// ================================================================ listen ==============================
function runListener() {
  if (!APP_TOKEN) die('SLACK_APP_TOKEN missing')
  const seen = new Set(), peerTimes = [], chanName = new Map(), myThreads = new Set(), notMine = new Set(), APP_USER = new Map()
  let seq = 0

  const channelName = async (id, isDm) => {
    if (!chanName.has(id)) chanName.set(id, isDm ? 'dm' : (await apiGet('conversations.info', { channel: id }).catch(() => ({}))).channel?.name || '?')
    return chanName.get(id)
  }
  const peerOk = () => {
    const now = Date.now()
    while (peerTimes.length && now - peerTimes[0] > 3600e3) peerTimes.shift()
    if (peerTimes.length >= 20) return false
    peerTimes.push(now)
    return true
  }
  async function inMyThread(channel, root) {
    if (myThreads.has(root)) return true
    if (notMine.has(root)) return false
    try {
      const d = await apiGet('conversations.replies', { channel, ts: root, limit: 200 })
      const m = (d.messages || []).some(q => q.user === BOT || (q.bot_id && BOT_IDS.get(q.bot_id) === BOT) ||
        names(LEAD).test(render(q.text)) || (ALLOWED.has(q.user) && ALL_RE.test(render(q.text))))
      ;(m ? myThreads : notMine).add(root)
      return m
    } catch { return false }
  }
  async function botUser(bot_id) {
    if (BOT_IDS.has(bot_id)) return BOT_IDS.get(bot_id)
    let uid = null
    try {
      const b = (await apiGet('bots.info', { bot: bot_id })).bot
      uid = b.user_id || null
      if (!uid && b.app_id) {
        if (!APP_USER.size) {
          for (const [bid, u] of [...BOT_IDS]) {
            const a = (await apiGet('bots.info', { bot: bid }).catch(() => ({}))).bot?.app_id
            if (a) APP_USER.set(a, u)
          }
        }
        uid = APP_USER.get(b.app_id) || null
      }
      if (ALERT_NAMES.includes(b.name)) { uid = uid || `app:${b.app_id}`; ALERTERS.set(uid, b.name) }
    } catch {}
    BOT_IDS.set(bot_id, uid)
    return uid
  }

  // One file per message; written to a temp name first so the waiter and the hook never see half a message.
  function deliver(content, meta) {
    const attrs = Object.entries(meta).filter(([, v]) => v !== undefined && v !== null && v !== '')
      .map(([k, v]) => `${k}="${xmlAttr(v)}"`).join(' ')
    const name = `${Date.now()}-${String(++seq).padStart(4, '0')}-${meta.kind}.msg`
    const tmp = path.join(INBOX, `.${name}.tmp`)
    fs.writeFileSync(tmp, `<channel source="slack" ${attrs}>\n${content}\n</channel>\n`)
    fs.renameSync(tmp, path.join(INBOX, name))
  }

  const OK_SUBTYPES = new Set([undefined, 'file_share', 'bot_message', 'thread_broadcast', 'me_message'])
  async function inbound(ev) {
    if (!OK_SUBTYPES.has(ev.subtype)) return
    const uid = ev.user || (ev.bot_id && await botUser(ev.bot_id))
    if (!uid || uid === BOT) return
    const fromRick = ALLOWED.has(uid), fromPeer = PEERS.has(uid), fromAlerter = ALERTERS.has(uid)
    if (!fromRick && !fromPeer && !fromAlerter) return
    const key = `${ev.channel}:${ev.ts}`
    if (seen.has(key)) return
    seen.add(key)
    if (seen.size > 2000) seen.delete(seen.values().next().value)

    const isDm = ev.channel_type === 'im'
    const root = ev.thread_ts && ev.thread_ts !== ev.ts ? ev.thread_ts : undefined
    let text = render(ev.text || '').trim()

    if (fromAlerter) {
      if (root) return
      const att = (ev.attachments || []).map(a => render(a.text || a.fallback || '')).filter(Boolean).join('\n')
      const content = [text, att].filter(Boolean).join('\n')
      if (!content) return
      deliver(content, { channel_id: ev.channel, channel: await channelName(ev.channel), post_id: ev.ts, user: ALERTERS.get(uid), kind: 'alert' })
      log(`in alert post=${ev.ts}`)
      return
    }

    const mentioned = names(LEAD).test(text)
    const namesOthers = [...PEERS.values()].some(n => names(n).test(text))
    // A lead's @here/@channel reaches every lead (2026-11-28: an unaddressed FYI from a lead reached nobody).
    const toAll = (fromPeer && ALL_RE.test(text)) || fromRick && (ALL_RE.test(text) || (!isDm && !root && !mentioned && !namesOthers))
    const inThread = fromRick && !isDm && !mentioned && !toAll && !namesOthers && !!root && await inMyThread(ev.channel, root)
    if (!isDm && !mentioned && !toAll && !inThread) { log(`drop ${fromRick ? 'rick' : 'peer'} post=${ev.ts} reason=not-addressed`); return }
    if (fromPeer && isDm) return
    const kind = fromRick ? (isDm ? 'dm' : (mentioned ? 'mention' : (toAll ? 'all' : 'thread'))) : 'peer'
    if (!isDm) { const r = root || ev.ts; myThreads.add(r); notMine.delete(r) }
    if (kind === 'peer' && !peerOk()) { log(`drop peer post=${ev.ts} reason=peer-limit`); return }
    if (ev.files?.length) {
      text += `\n[attached files: ${ev.files.map(f => `${f.id} (${f.name}, ${f.size} bytes)`).join(', ')} — read with the slack fetch_file tool]`
    }
    if (!text) return
    const meta = { channel_id: ev.channel, channel: await channelName(ev.channel, isDm), post_id: ev.ts,
      user: fromRick ? ALLOWED.get(uid) : PEERS.get(uid), kind }
    if (root) meta.root_id = root
    deliver(text, meta)
    inflightAdd(ev.channel, ev.ts, kind)   // ✅ on reply; 👀 is the lead's own read receipt (react tool, Rick 2026-11-25)
    try { fs.writeFileSync(path.join(UNANSWERED, `${ev.channel}_${ev.ts}`), JSON.stringify({ from: meta.user, kind, at: Date.now(), reminded: false })) } catch {}
    log(`in ${kind} ${meta.channel} post=${ev.ts} root=${root || '-'} chars=${text.length}`)
  }

  async function reaction(ev, added) {
    const fromRick = ALLOWED.has(ev.user), fromPeer = PEERS.has(ev.user)
    if (!fromRick && !fromPeer) return
    if (ev.item_user !== BOT || ev.item?.type !== 'message') return
    const { channel, ts } = ev.item
    const who = fromRick ? ALLOWED.get(ev.user) : PEERS.get(ev.user)
    if (fromPeer && ['eyes', 'white_check_mark', 'inbox_tray'].includes(ev.reaction)) return   // another lead's receipts (📥 = read, nothing needed)
    if (fromPeer && !peerOk()) return
    const d = await apiGet('conversations.history', { channel, latest: ts, inclusive: true, limit: 1 }).catch(() => ({}))
    const q = d.messages?.[0]?.ts === ts ? d.messages[0] : null
    const m = q ? { text: render(q.text), thread_ts: q.thread_ts || ts } : { text: '', thread_ts: ts }
    const snippet = m.text.replace(/\s+/g, ' ').slice(0, 160)
    deliver(`${who} ${added ? 'reacted' : 'removed reaction'} :${ev.reaction}: on your post: "${snippet}${m.text.length > 160 ? '…' : ''}"`, {
      channel_id: channel, channel: await channelName(channel, channel.startsWith('D')), post_id: ts, root_id: m.thread_ts,
      user: who, kind: fromRick ? 'reaction' : 'peer-reaction', emoji: ev.reaction, action: added ? 'added' : 'removed' })
    log(`in reaction ${added ? '+' : '-'}${ev.reaction} post=${ts}`)
  }

  // If the lead's dsh Host is down, messages wait in the inbox; Rick is told in his DM, once per stuck message.
  const STUCK_MIN = +(process.env.STUCK_MINUTES ?? 10)
  const told = new Set()
  let rickDm = null
  setInterval(async () => {
    if (!STUCK_MIN) return
    let stuck = []
    try { stuck = fs.readdirSync(INBOX).filter(n => n.endsWith('.msg') && !told.has(n) && Date.now() - +n.split('-')[0] > STUCK_MIN * 60e3) } catch {}
    if (!stuck.length) return
    stuck.forEach(n => told.add(n))
    try {
      rickDm ||= (await api('conversations.open', { users: [...ALLOWED.keys()][0] })).channel.id
      await api('chat.postMessage', { channel: rickDm, markdown_text: `<@${[...ALLOWED.keys()][0]}> ${LEAD}: ${stuck.length} message(s) have waited over ${STUCK_MIN} min without being picked up; the session may be stuck. Check its dsh page.` })
      log(`stuck notice for ${stuck.length}`)
    } catch (e) { log(`stuck notice failed: ${e.message}`) }
  }, 60e3)

  setInterval(async () => {
    let names = []
    try { names = fs.readdirSync(UNANSWERED) } catch {}
    for (const n of names) {
      const f = path.join(UNANSWERED, n), [ch, ts] = n.split('_')
      let u; try { u = JSON.parse(fs.readFileSync(f, 'utf8')) } catch { continue }
      const age = (Date.now() - u.at) / 60e3
      if (age >= WARN_MIN) {
        try { fs.unlinkSync(f) } catch { continue }
        const who = ALLOWED_NAMES.includes(u.from) ? 'Rick' : u.from
        const link = (await apiGet('chat.getPermalink', { channel: ch, message_ts: ts }).catch(() => ({}))).permalink || `post ${ts}`
        api('chat.postMessage', { channel: ch, markdown_text: `⚠ ${LEAD} has not answered ${who}'s ${u.kind === 'dm' ? 'DM' : 'post'} from ${WARN_MIN} min ago (no 👀/📥, no reply): ${link}` })
          .then(() => log(`warn unanswered ${ch} post=${ts} from=${u.from}`)).catch(e => log(`warn FAILED ${e.message}`))
      } else if (age >= REMIND_MIN && !u.reminded) {
        u.reminded = true
        try { fs.writeFileSync(f, JSON.stringify(u)) } catch {}
        deliver(`Reminder from the bridge: ${u.from}'s ${u.kind} event (post_id ${ts}) has had no receipt and no reply for ${REMIND_MIN} min. ` +
          `React now: 👀 and answer it, or 📥 if nothing is needed from you; at ${WARN_MIN} min the bridge posts a warning in the channel.`,
          { channel_id: ch, channel: await channelName(ch, ch.startsWith('D')), post_id: ts, user: 'bridge', kind: 'reminder' })
        log(`remind unanswered ${ch} post=${ts} from=${u.from}`)
      }
    }
  }, 30e3)

  let backoff = 1000
  async function connect() {
    let url
    try { url = (await api('apps.connections.open', {}, APP_TOKEN)).url } catch (e) {
      log(`socket open failed (${e.message}); retry in ${backoff / 1000}s`)
      setTimeout(connect, backoff); backoff = Math.min(backoff * 2, 60e3); return
    }
    const ws = new WebSocket(url)
    let closed = false
    const again = why => {
      if (closed) return
      closed = true
      try { ws.close() } catch {}
      log(`socket closed (${why}); reconnect in ${backoff / 1000}s`)
      setTimeout(connect, backoff); backoff = Math.min(backoff * 2, 60e3)
    }
    ws.onmessage = e => {
      let m
      try { m = JSON.parse(e.data) } catch { return }
      if (m.envelope_id) ws.send(JSON.stringify({ envelope_id: m.envelope_id }))
      if (m.type === 'hello') { backoff = 1000; log('socket connected'); return }
      if (m.type === 'disconnect') return again(`disconnect ${m.reason || ''}`)
      if (m.type !== 'events_api') return
      const ev = m.payload?.event || {}
      if (ev.type === 'message') inbound(ev).catch(err => log(`inbound error ${err.message}`))
      if (ev.type === 'reaction_added' || ev.type === 'reaction_removed') reaction(ev, ev.type === 'reaction_added').catch(err => log(`reaction error ${err.message}`))
    }
    ws.onclose = () => again('close')
    ws.onerror = () => again('error')
  }

  ;(async () => {
    for (let wait = 2000; ; wait = Math.min(wait * 2, 30e3)) {
      try { await login(true); break } catch (e) { log(`slack not reachable (${e.message}); retry in ${wait / 1000}s`); await new Promise(r => setTimeout(r, wait)) }
    }
    log(`listen lead=${LEAD} bot=${BOT} pid=${process.pid} state=${STATE}`)
    connect()
  })()
  process.on('SIGTERM', () => { log('SIGTERM'); process.exit(0) })
}

// ================================================================ mcp =================================
function runMcp() {
  const TOOLS = [{
    name: 'reply',
    description: `Post a Slack message as ${LEAD}: answer a <channel source="slack"> message (same channel_id, no root_id), or tell Rick something in #leads or his DM. It is the only way anything you write reaches Slack.`,
    inputSchema: { type: 'object', required: ['channel_id', 'text'], properties: {
      channel_id: { type: 'string', description: 'Slack channel id from the message' },
      text: { type: 'string', description: 'Message (standard Markdown)' },
      root_id: { type: 'string', description: 'Thread root timestamp. Omit: Rick wants every reply at the channel level.' },
      files: { type: 'array', maxItems: 10, description: `Attachments: {name, content} for text you write, or {path} for a file copied into ${FILES}/out first.`,
        items: { type: 'object', properties: { name: { type: 'string' }, content: { type: 'string' }, path: { type: 'string' } } } },
    } },
  }, {
    name: 'react',
    description: 'Add an emoji reaction to a Slack message. Receipt on every message from Rick or another lead as soon as you have read it: "eyes" = read, a reply follows (✅ is added when you reply in that channel); "inbox_tray" = read and filed, nothing needed from me (no reply; never an approval).',
    inputSchema: { type: 'object', required: ['channel_id', 'post_id'], properties: {
      channel_id: { type: 'string', description: 'Slack channel id from the message' },
      post_id: { type: 'string', description: 'post_id of the message' },
      emoji: { type: 'string', description: 'emoji name without colons, default eyes' },
    } },
  }, {
    name: 'fetch_file',
    description: `Download an attachment from a Slack message (file id from "[attached files: …]") into ${FILES}/in and return its local path.`,
    inputSchema: { type: 'object', required: ['file_id'], properties: { file_id: { type: 'string' } } },
  }]

  const ready = login(false).catch(e => log(`login failed: ${e.message}`))
  const mentionize = t => t.split(/(```[\s\S]*?```|`[^`\n]*`)/).map((p, i) => i % 2 ? p : p.replace(/(^|[^\w-])@([a-z][\w-]*)(?![\w-])/g, (m, pre, n) => {
    const id = (ALLOWED_NAMES.includes(n) || n === LEAD || PEER_NAMES.includes(n)) && ID_OF(n)
    return id ? `${pre}<@${id}>` : m
  })).join('')
  const split = (md, max = 11000) => {
    const out = []
    let rest = md
    while (rest.length > max) {
      let cut = rest.lastIndexOf('\n', max)
      if (cut < max * 0.5) cut = rest.lastIndexOf(' ', max)
      if (cut < max * 0.5) cut = max
      out.push(rest.slice(0, cut)); rest = rest.slice(cut).replace(/^\n/, '')
    }
    if (rest.length) out.push(rest)
    return out
  }

  async function reply({ channel_id, text, root_id, files = [] }) {
    if (!channel_id || !text) throw new Error('reply needs channel_id and text')
    let last
    for (const chunk of split(mentionize(text))) {
      last = await api('chat.postMessage', { channel: channel_id, markdown_text: chunk, ...(root_id ? { thread_ts: root_id } : {}), unfurl_links: false, unfurl_media: false })
    }
    let n = 0
    if (files.length) {
      const done = [], root = fs.realpathSync(FILES)
      for (const f of files.slice(0, 10)) {
        let name, data
        if (f.path) {
          const real = fs.realpathSync(f.path)
          if (!real.startsWith(root + path.sep)) throw new Error(`attach path must be under ${FILES} (copy the file there first)`)
          name = f.name || path.basename(real); data = fs.readFileSync(real)
        } else if (f.name && typeof f.content === 'string') {
          name = path.basename(f.name); data = Buffer.from(f.content, 'utf8')
        } else throw new Error('each file needs {path} or {name, content}')
        const u = await apiGet('files.getUploadURLExternal', { filename: name, length: data.length })
        const r = await fetch(u.upload_url, { method: 'POST', body: data })
        if (!r.ok) throw new Error(`upload ${name} -> ${r.status}`)
        done.push({ id: u.file_id, title: name })
      }
      await api('files.completeUploadExternal', { files: done, channel_id, ...(root_id ? { thread_ts: root_id } : {}) })
      n = done.length
    }
    for (const f of fs.readdirSync(UNANSWERED)) if (f.startsWith(`${channel_id}_`)) try { fs.unlinkSync(path.join(UNANSWERED, f)) } catch {}
    // Receipts, as in the bridges: a reply in a channel turns every 👀 there into ✅ (a thread reply: only that thread's root).
    for (const f of fs.readdirSync(INFLIGHT)) {
      const [ch, ts] = f.split('_')
      if (ch !== channel_id || (root_id && ts !== root_id)) continue
      try { fs.unlinkSync(path.join(INFLIGHT, f)) } catch { continue }
      react(ch, ts, 'eyes', true); react(ch, ts, 'white_check_mark')
    }
    log(`reply ${channel_id} chars=${text.length} files=${n} post=${last?.ts}`)
    return `sent (post ${last?.ts})`
  }

  async function reactTool({ channel_id, post_id, emoji = 'eyes' }) {
    if (!channel_id || !post_id) throw new Error('react needs channel_id and post_id')
    try { await api('reactions.add', { channel: channel_id, timestamp: post_id, name: String(emoji).replace(/:/g, '') }) } catch (e) {
      if (!/already_reacted/.test(e.message)) throw e
    }
    try { fs.unlinkSync(path.join(UNANSWERED, `${channel_id}_${post_id}`)) } catch {}
    log(`react ${emoji} ${channel_id} post=${post_id}`)
    return 'reacted'
  }

  async function fetchFile({ file_id }) {
    if (!/^F[A-Z0-9]{6,}$/.test(file_id || '')) throw new Error('bad file_id')
    const { file } = await apiGet('files.info', { file: file_id })
    const r = await fetch(file.url_private_download || file.url_private, { headers: { Authorization: `Bearer ${BOT_TOKEN}` } })
    if (!r.ok) throw new Error(`download -> ${r.status}`)
    const dest = path.join(FILES, 'in', `${file_id}-${path.basename(file.name || 'file').replace(/[^\w.+-]/g, '_')}`)
    fs.writeFileSync(dest, Buffer.from(await r.arrayBuffer()), { mode: 0o600 })
    log(`fetch_file ${file_id} bytes=${file.size}`)
    return `saved ${file.name} (${file.size} bytes, ${file.mimetype}) to ${dest}`
  }

  const send = o => process.stdout.write(JSON.stringify({ jsonrpc: '2.0', ...o }) + '\n')
  readline.createInterface({ input: process.stdin }).on('line', async line => {
    let m
    try { m = JSON.parse(line) } catch { return }
    const { id, method, params } = m
    if (method === 'initialize') return send({ id, result: { protocolVersion: params?.protocolVersion || '2025-06-18', capabilities: { tools: {} }, serverInfo: { name: 'slack', version: '2.0.0' } } })
    if (method === 'tools/list') return send({ id, result: { tools: TOOLS } })
    if (method === 'tools/call') {
      await ready
      const fn = { reply, react: reactTool, fetch_file: fetchFile }[params?.name]
      if (!fn) return send({ id, result: { isError: true, content: [{ type: 'text', text: `unknown tool ${params?.name}` }] } })
      try { return send({ id, result: { content: [{ type: 'text', text: await fn(params.arguments || {}) }] } }) } catch (e) {
        log(`${params.name} FAILED: ${e.message}`)
        return send({ id, result: { isError: true, content: [{ type: 'text', text: `slack error: ${e.message}` }] } })
      }
    }
    if (id !== undefined && method) send({ id, result: {} })
  }).on('close', () => process.exit(0))
}
