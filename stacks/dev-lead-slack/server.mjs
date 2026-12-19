#!/usr/bin/env node
// dev-lead's Slack, as an MCP server over Streamable HTTP (POST /mcp, one JSON answer per request, no sessions, no SSE).
// For the Orca/Antigravity agent on rick-dev (Rick 2026-12-14). Pull only: the agent posts, reacts and reads new
// messages when it checks; nothing is pushed into its turns. Callers are allowed by their tailnet address (ALLOW).
// Node built-ins only. The bot token comes from ENV_FILE (SLACK_BOT_TOKEN=xoxb-…), never from the caller.
import fs from 'node:fs'
import http from 'node:http'
import path from 'node:path'

const E = process.env
const die = m => { console.error(`dev-lead-slack: ${m}`); process.exit(2) }
const TOKEN = (fs.readFileSync(E.ENV_FILE || die('ENV_FILE?'), 'utf8').match(/^SLACK_BOT_TOKEN=(.+)$/m) || [])[1]?.trim() || die('no SLACK_BOT_TOKEN')
const LEAD = E.LEAD_NAME || 'dev-lead', CHANNEL = E.CHANNEL || die('CHANNEL?'), STATE = E.STATE_DIR || '/state'
const ALERTS = E.ALERTS || ''   // optional second channel (#loop-alerts), read only: every new post is returned
const ALLOW = new Set((E.ALLOW || '').split(',').map(s => s.trim()).filter(Boolean))
const [HOST, PORT] = (E.LISTEN || die('LISTEN?')).split(':')
const CURSOR = path.join(STATE, 'cursor.json'), DIRCACHE = path.join(STATE, 'users.json')
const log = m => console.log(`${new Date().toISOString()} ${m}`)

async function api(method, args = {}, get = false) {
  for (let i = 0; ; i++) {
    const r = get
      ? await fetch(`https://slack.com/api/${method}?${new URLSearchParams(args)}`, { headers: { Authorization: `Bearer ${TOKEN}` } })
      : await fetch(`https://slack.com/api/${method}`, { method: 'POST', headers: { Authorization: `Bearer ${TOKEN}`, 'Content-Type': 'application/json; charset=utf-8' }, body: JSON.stringify(args) })
    if (r.status === 429 && i < 3) { await new Promise(s => setTimeout(s, 1000 * (+r.headers.get('retry-after') || 2))); continue }
    const d = await r.json().catch(() => ({ ok: false, error: `http ${r.status}` }))
    if (!d.ok) throw new Error(`${method}: ${d.error}`)
    return d
  }
}

// People and bots: id <-> name (people by username, bots by real name, as the lead bridge does). Refreshed hourly.
let NAME = new Map(), ID = new Map(), SELF = null, dirAt = 0
async function directory() {
  if (Date.now() - dirAt < 3600e3 && NAME.size) return
  let users = []
  try {
    let cursor = ''
    do { const d = await api('users.list', { limit: 200, ...(cursor && { cursor }) }, true); users.push(...d.members); cursor = d.response_metadata?.next_cursor || '' } while (cursor)
    fs.writeFileSync(DIRCACHE, JSON.stringify(users.map(u => ({ id: u.id, name: u.name, real_name: u.real_name, is_bot: u.is_bot, deleted: u.deleted }))))
  } catch (e) { log(`users.list failed (${e.message}); using the saved list`); try { users = JSON.parse(fs.readFileSync(DIRCACHE, 'utf8')) } catch { } }
  NAME = new Map(); ID = new Map()
  for (const u of users.filter(u => !u.deleted)) { const n = u.is_bot ? (u.real_name || u.profile?.real_name || u.name) : u.name; NAME.set(u.id, n); ID.set(n, u.id) }
  SELF ||= (await api('auth.test')).user_id
  dirAt = Date.now()
}

// Slack -> text: rich_text blocks are the real content of Markdown posts (their `text` fallback can drop lists).
function inline(els) {
  return (els || []).map(e => {
    switch (e.type) {
      case 'text': { let t = e.text || ''; const s = e.style || {}; if (s.code) return '`' + t + '`'; if (s.bold) t = `*${t}*`; if (s.italic) t = `_${t}_`; return t }
      case 'link': return e.text && e.text !== e.url ? `${e.text} (${e.url})` : e.url
      case 'user': return `@${NAME.get(e.user_id) || e.user_id}`
      case 'channel': return `#${e.channel_id}`
      case 'broadcast': return `@${e.range}`
      case 'emoji': return e.unicode ? e.unicode.split('-').map(h => String.fromCodePoint(parseInt(h, 16))).join('') : `:${e.name}:`
      default: return e.text || ''
    }
  }).join('')
}
function blocksText(blocks) {
  const out = []
  const el = b => {
    if (b.type === 'rich_text_section') out.push(inline(b.elements))
    else if (b.type === 'rich_text_preformatted') out.push('```\n' + inline(b.elements) + '\n```')
    else if (b.type === 'rich_text_quote') out.push(inline(b.elements).split('\n').map(l => '> ' + l).join('\n'))
    else if (b.type === 'rich_text_list') (b.elements || []).forEach((it, i) => out.push('    '.repeat(b.indent || 0) + (b.style === 'ordered' ? `${(b.offset || 0) + i + 1}. ` : '• ') + inline(it.elements)))
    else if (b.elements) b.elements.forEach(el)
  }
  for (const b of blocks || []) {
    if (b.type === 'rich_text') (b.elements || []).forEach(el)
    else if (b.type === 'markdown' && b.text) out.push(b.text)
    else if (b.type === 'section' && b.text?.text) out.push(plain(b.text.text))
    else if (b.type === 'header' && b.text?.text) out.push(`*${b.text.text}*`)
    else if (b.type === 'table' && Array.isArray(b.rows) && b.rows.length) {
      // markdown tables arrive as table blocks (same fix as lead-channel f966df5, 2026-12-19)
      const cell = c => (c?.type === 'raw_text' ? (c.text || '')
        : c?.type === 'rich_text' ? (() => { const keep = out.length; (c.elements || []).forEach(el); return out.splice(keep).join(' ') })()
        : typeof c?.text === 'string' ? plain(c.text) : '').replace(/\|/g, '\\|').replace(/\n/g, ' ')
      const cols = Math.max(...b.rows.map(r => (Array.isArray(r) ? r.length : 0)))
      const row = r => '| ' + Array.from({ length: cols }, (_, i) => cell(r?.[i])).join(' | ') + ' |'
      out.push([row(b.rows[0]), '|' + ' --- |'.repeat(cols), ...b.rows.slice(1).map(row)].join('\n'))
    }
  }
  return out.map(x => x.replace(/\n$/, '')).join('\n').trim()
}
const plain = t => (t || '').replace(/<@(\w+)(\|[^>]*)?>/g, (m, id) => `@${NAME.get(id) || id}`).replace(/<!(here|channel|everyone)(\|[^>]*)?>/g, '@$1')
  .replace(/<(https?:[^|>]+)\|([^>]+)>/g, '$2 ($1)').replace(/<(https?:[^>]+)>/g, '$1').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&')
const msgText = m => blocksText(m.blocks) || plain(m.text)
// text -> Slack: @rgrashel / @<bot> become real mentions (outside code).
const mentionize = t => t.split(/(```[\s\S]*?```|`[^`\n]*`)/).map((p, i) => i % 2 ? p
  : p.replace(/(^|[^\w-])@([a-z][\w-]*)(?![\w-])/g, (m, pre, n) => ID.has(n) ? `${pre}<@${ID.get(n)}>` : (['here', 'channel'].includes(n) ? `${pre}<!${n}>` : m))).join('')

const TOOLS = [
  { name: 'slack_post', description: `Post a message in #leads as ${LEAD} (standard Markdown; tables need a blank line before them). Write @lab-lead, @rgrashel, @ground-control-lead etc. to mention someone; a post that mentions no one reaches no lead. Never post secrets.`,
    inputSchema: { type: 'object', properties: { text: { type: 'string', description: 'the message' } }, required: ['text'] } },
  { name: 'slack_read', description: `New messages in #leads since your last read, plus every new #loop-alerts post (read only; labelled [#loop-alerts]) (oldest first), each with post_id, time (UTC), author and text, and attached files (file_id, name). By default only messages that mention @${LEAD}, @here/@channel, or come from rgrashel; all=true returns every new message. Call it at the start of a step and whenever Rick says "check Slack".`,
    inputSchema: { type: 'object', properties: { all: { type: 'boolean', description: 'every new message, not just those for you' }, peek: { type: 'boolean', description: 'do not move the read marker' } } } },
  { name: 'slack_react', description: 'React to a message in #leads: "eyes" = read, a reply follows; "inbox_tray" = read, nothing needed. Use one of them on every message addressed to you.',
    inputSchema: { type: 'object', properties: { post_id: { type: 'string' }, emoji: { type: 'string', enum: ['eyes', 'inbox_tray', 'white_check_mark'] } }, required: ['post_id', 'emoji'] } },
  { name: 'slack_fetch_file', description: 'Get a text file attached to a #leads message (by file_id from slack_read); returns its content (text files up to 256 KB).',
    inputSchema: { type: 'object', properties: { file_id: { type: 'string' } }, required: ['file_id'] } },
]

const readCursor = (f = CURSOR) => { try { return JSON.parse(fs.readFileSync(f, 'utf8')).ts } catch { return null } }
const ACURSOR = path.join(STATE, 'alerts-cursor.json')
// New #loop-alerts posts since the last read (all of them: alerts are for every lead), oldest first.
async function readAlerts(peek) {
  if (!ALERTS) return []
  const oldest = readCursor(ACURSOR) || String(Date.now() / 1000 - 3600)
  const d = await api('conversations.history', { channel: ALERTS, oldest, limit: 200 }, true)
  const msgs = (d.messages || []).sort((x, y) => +x.ts - +y.ts)
  if (msgs.length && !peek) fs.writeFileSync(ACURSOR, JSON.stringify({ ts: msgs[msgs.length - 1].ts }))
  return msgs.filter(m => m.user !== SELF).map(m => `[#loop-alerts | ${new Date(+m.ts * 1000).toISOString().slice(0, 16)}Z | ${NAME.get(m.user) || m.username || m.bot_id}]\n${msgText(m)}`)
}
async function call(name, a = {}) {
  await directory()
  if (name === 'slack_post') {
    const text = String(a.text || '').trim(); if (!text) throw new Error('empty text')
    if (text.length > 11000) throw new Error('too long (max 11,000 characters); split it')
    const d = await api('chat.postMessage', { channel: CHANNEL, markdown_text: mentionize(text), unfurl_links: false })
    log(`post ${d.ts} (${text.length} chars)`)
    return `posted in #leads, post_id ${d.ts}`
  }
  if (name === 'slack_read') {
    let oldest = readCursor()
    if (!oldest) oldest = String(Date.now() / 1000 - 6 * 3600)          // first read: the last 6 hours
    const msgs = []; let cursor = ''
    do { const d = await api('conversations.history', { channel: CHANNEL, oldest, limit: 200, ...(cursor && { cursor }) }, true); msgs.push(...d.messages); cursor = d.response_metadata?.next_cursor || '' } while (cursor && msgs.length < 1000)
    msgs.sort((x, y) => +x.ts - +y.ts)
    const me = new RegExp(`(^|[^\\w-])@(${LEAD}|here|channel|everyone)(?![\\w-])`)
    const rows = []
    for (const m of msgs) {
      if (m.user === SELF || (m.subtype && !['file_share', 'thread_broadcast', 'bot_message'].includes(m.subtype))) continue
      const who = NAME.get(m.user) || m.username || m.user || m.bot_id, text = msgText(m)
      if (!a.all && !(me.test(text) || who === 'rgrashel')) continue
      const files = (m.files || []).map(f => `${f.id} ${f.name}`)
      rows.push(`[post_id ${m.ts} | ${new Date(+m.ts * 1000).toISOString().slice(0, 16)}Z | ${who}]${m.reply_count ? ` (${m.reply_count} thread replies)` : ''}\n${text}${files.length ? `\n[files: ${files.join(', ')}]` : ''}`)
    }
    if (msgs.length && !a.peek) fs.writeFileSync(CURSOR, JSON.stringify({ ts: msgs[msgs.length - 1].ts }))
    log(`read ${rows.length}/${msgs.length}${a.all ? ' all' : ''}${a.peek ? ' peek' : ''}`)
    rows.push(...await readAlerts(a.peek))
    const skipped = msgs.filter(m => m.user !== SELF).length - rows.length + rows.filter(r => r.startsWith('[#loop-alerts')).length
    return rows.length ? rows.join('\n\n') + (skipped > 0 ? `\n\n(${skipped} other new messages not for you; all=true shows them)` : '')
      : `no new messages for you${skipped > 0 ? ` (${skipped} others; all=true shows them)` : ''}`
  }
  if (name === 'slack_react') {
    const e = String(a.emoji || '').trim(), name = { '👀': 'eyes', '📥': 'inbox_tray', '✅': 'white_check_mark' }[e] || e.replace(/^:+|:+$/g, '')   // agy sent a form Slack rejects (invalid_name, 03:04Z)
    await api('reactions.add', { channel: CHANNEL, timestamp: String(a.post_id), name }).catch(e => { if (!/already_reacted/.test(e.message)) throw e })
    return `reacted :${name}: on ${a.post_id}`
  }
  if (name === 'slack_fetch_file') {
    const f = (await api('files.info', { file: String(a.file_id) }, true)).file
    if (!(f.channels || []).includes(CHANNEL) && !(f.groups || []).includes(CHANNEL)) throw new Error('that file is not in #leads')
    if (f.size > 262144) throw new Error(`too large (${f.size} bytes)`)
    const r = await fetch(f.url_private_download || f.url_private, { headers: { Authorization: `Bearer ${TOKEN}` } })
    const buf = Buffer.from(await r.arrayBuffer())
    if (buf.includes(0)) throw new Error(`${f.name} is not a text file (${f.mimetype})`)
    return `${f.name} (${f.size} bytes):\n${buf.toString('utf8')}`
  }
  throw new Error(`unknown tool ${name}`)
}

async function rpc(m) {
  const ok = result => ({ jsonrpc: '2.0', id: m.id, result })
  switch (m.method) {
    case 'initialize': return ok({ protocolVersion: m.params?.protocolVersion || '2025-06-18', capabilities: { tools: {} }, serverInfo: { name: 'dev-lead-slack', version: '1' },
      instructions: `You are ${LEAD} in Slack (workspace The Outback, channel #leads). Read with slack_read, answer with slack_post, receipts with slack_react. Rules: no threads; start replies to Rick with @rgrashel; times in UTC; never post secrets.` })
    case 'ping': return ok({})
    case 'tools/list': return ok({ tools: TOOLS })
    case 'tools/call':
      try { return ok({ content: [{ type: 'text', text: await call(m.params?.name, m.params?.arguments) }] }) }
      catch (e) { log(`${m.params?.name} failed: ${e.message}`); return ok({ content: [{ type: 'text', text: `error: ${e.message}` }], isError: true }) }
    default: return m.id === undefined ? null : { jsonrpc: '2.0', id: m.id, error: { code: -32601, message: `no method ${m.method}` } }
  }
}

http.createServer(async (req, res) => {
  const ip = (req.socket.remoteAddress || '').replace(/^::ffff:/, '')
  const send = (code, body, type = 'application/json') => { res.writeHead(code, { 'Content-Type': type }); res.end(body) }
  if (!ALLOW.has(ip)) { log(`refused ${ip}`); return send(403, '{"error":"forbidden"}') }
  if (req.url.split('?')[0] !== '/mcp') return send(404, '{"error":"not found"}')
  if (req.method === 'GET') return send(405, '{"error":"no event stream; POST only"}')
  if (req.method === 'DELETE') return send(200, '{}')
  if (req.method !== 'POST') return send(405, '{"error":"POST only"}')
  let body = ''; for await (const c of req) { body += c; if (body.length > 1e6) return send(413, '{"error":"too large"}') }
  let msg; try { msg = JSON.parse(body) } catch { return send(400, JSON.stringify({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'parse error' } })) }
  const out = (await Promise.all((Array.isArray(msg) ? msg : [msg]).map(rpc))).filter(Boolean)
  if (!out.length) { res.writeHead(202); return res.end() }
  send(200, JSON.stringify(Array.isArray(msg) ? out : out[0]))
}).listen(+PORT, HOST, () => log(`listening ${HOST}:${PORT}, allow ${[...ALLOW].join(',')}, channel ${CHANNEL}`))
