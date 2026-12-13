#!/usr/bin/env node
// Multi-bot, agent-agnostic Slack Socket Mode bridge for Orca (Node 24 built-ins only, zero deps).
// - Holds one Slack Socket Mode WebSocket per bot configured in bots.json.
// - Exposes one 0600 Unix socket (/state/mcp.sock) for per-bot stdio MCP proxies (`mcp-proxy.py --bot <name>`).
// - Sends inbound Slack wakes as newline-delimited JSON to /state/wake.sock (host `orca-slack-wake.service`),
//   which calls `orca-ide orchestration send --from slack-bridge --to bot:<orca_bot>`.
import fs from 'node:fs'
import net from 'node:net'
import path from 'node:path'

const CONFIG_PATH = process.env.BRIDGE_CONFIG || '/app/bots.json'
const SECRETS_DIR = process.env.BRIDGE_SECRETS_DIR || '/run/secrets'
const STATE_DIR = process.env.BRIDGE_STATE_DIR || '/state'
const MCP_SOCK = path.join(STATE_DIR, 'mcp.sock')
const WAKE_SOCK = path.join(STATE_DIR, 'wake.sock')
const SLACK_API_BASE = 'https://slack.com/api'
const PEER_LIMIT = 20
const REMIND_MS = 10 * 60e3
const WARN_MS = 20 * 60e3

const log = (bot, msg) => console.log(`${new Date().toISOString()} [${bot}] ${msg}`)

function readEnvFile(filePath) {
  const env = {}
  for (const raw of fs.readFileSync(filePath, 'utf8').split(/\r?\n/)) {
    const line = raw.trim()
    if (!line || line.startsWith('#')) continue
    const eq = line.indexOf('=')
    if (eq === -1) continue
    env[line.slice(0, eq).trim()] = line.slice(eq + 1).trim().replace(/^(['"])(.*)\1$/, '$2')
  }
  return env
}

function sendWake(payload) {
  return new Promise((resolve, reject) => {
    const sock = net.createConnection(WAKE_SOCK)
    let buf = ''
    let settled = false
    const finish = (err, val) => {
      if (settled) return
      settled = true
      try { sock.destroy() } catch {}
      err ? reject(err) : resolve(val)
    }
    sock.setTimeout(30e3, () => finish(new Error('wake socket timeout')))
    sock.on('error', err => finish(err))
    sock.on('connect', () => { sock.write(JSON.stringify(payload) + '\n') })
    sock.on('data', chunk => {
      buf += chunk.toString('utf8')
      const nl = buf.indexOf('\n')
      if (nl !== -1) {
        try { finish(null, JSON.parse(buf.slice(0, nl))) } catch (e) { finish(e) }
      }
    })
    sock.on('end', () => {
      if (!settled) finish(new Error('wake socket closed without response'))
    })
  })
}

function buildTools(botName, filesDir) {
  return [
    {
      name: 'reply',
      description: `Post a Slack message as ${botName} (standard Markdown). Use for Slack replies, alerts, or DMs. Pass username and icon_emoji only if this Slack app has chat:write.customize.`,
      inputSchema: {
        type: 'object',
        properties: {
          channel_id: { type: 'string', description: 'Slack channel or DM id (e.g. C0CGU2X9LAW or D0CGU14JRSN)' },
          text: { type: 'string', description: 'Message text (standard Markdown)' },
          root_id: { type: 'string', description: 'Optional thread root ts. Omit for channel-level replies.' },
          username: { type: 'string', description: 'Optional custom display name (requires chat:write.customize scope)' },
          icon_emoji: { type: 'string', description: 'Optional custom icon emoji shortcode, e.g. :wrench: (requires chat:write.customize scope)' },
          files: {
            type: 'array',
            maxItems: 10,
            description: `Attachments (max 10): {name, content} for text, or {path} under ${filesDir}.`,
            items: {
              type: 'object',
              properties: {
                name: { type: 'string' },
                content: { type: 'string' },
                path: { type: 'string' },
              },
            },
          },
        },
        required: ['channel_id', 'text'],
      },
    },
    {
      name: 'react',
      description: `Add or remove an emoji reaction on a Slack message as ${botName} (e.g. eyes, inbox_tray, white_check_mark).`,
      inputSchema: {
        type: 'object',
        properties: {
          channel_id: { type: 'string', description: 'Slack channel or DM id' },
          post_id: { type: 'string', description: 'Slack message ts' },
          emoji: { type: 'string', description: 'Emoji name without colons (e.g. eyes, inbox_tray)' },
          remove: { type: 'boolean', description: 'Set true to remove the reaction instead of adding it' },
        },
        required: ['channel_id', 'post_id', 'emoji'],
      },
    },
    {
      name: 'fetch_file',
      description: `Download a Slack file attachment by file_id into ${filesDir}/in/.`,
      inputSchema: {
        type: 'object',
        properties: {
          file_id: { type: 'string', description: 'Slack file ID (e.g. F012345678)' },
        },
        required: ['file_id'],
      },
    },
    {
      name: 'read_channel',
      description: `Read recent messages from a Slack channel or DM as ${botName}.`,
      inputSchema: {
        type: 'object',
        properties: {
          channel_id: { type: 'string', description: 'Slack channel or DM id' },
          limit: { type: 'integer', description: 'Number of recent messages (1-50, default 15)' },
        },
        required: ['channel_id'],
      },
    },
    {
      name: 'list_channels',
      description: `List Slack channels and DMs accessible to ${botName}.`,
      inputSchema: { type: 'object', properties: {} },
    },
  ]
}

const ALL_RE = /(^|[^\w-])@(here|channel|everyone|all)(?![\w-])/i
const OK_SUBTYPES = new Set([undefined, 'file_share', 'bot_message', 'thread_broadcast', 'me_message'])
const PEER_RECEIPT_EMOJIS = new Set(['eyes', 'white_check_mark', 'inbox_tray'])

class SlackBot {
  constructor(cfg, defaults, allBotNames) {
    this.name = cfg.name
    this.orcaBot = cfg.orca_bot || cfg.name
    this.server = cfg.server || null
    this.chatMode = cfg.chat_mode || defaults.chat_mode || 'home'
    this.dedicatedChatTitle = cfg.dedicated_chat_title || defaults.dedicated_chat_title || 'Slack Bridge'
    this.filesDir = cfg.files_dir || path.join(STATE_DIR, 'files', this.name)
    this.allowedNames = cfg.allowed_users || defaults.allowed_users || ['rgrashel']
    this.alertNames = cfg.alert_users || defaults.alert_users || ['watcher']
    const extPeers = cfg.external_peers || defaults.external_peers || []
    this.peerNames = [...new Set([...allBotNames, ...extPeers])].filter(n => n !== this.name)
    this.dirCache = path.join(STATE_DIR, `dir-${this.name}.json`)
    this.tools = buildTools(this.name, this.filesDir)

    const env = readEnvFile(path.join(SECRETS_DIR, `${this.name}.env`))
    this.botToken = env.SLACK_BOT_TOKEN
    this.appToken = env.SLACK_APP_TOKEN
    if (!this.botToken || !this.appToken) throw new Error(`missing Slack tokens for ${this.name}`)

    this.botUserId = null
    this.allowed = new Map()
    this.peers = new Map()
    this.alerters = new Map()
    this.botIds = new Map()
    this.appUsers = new Map()
    this.username = new Map()
    this.chanName = new Map()
    this.mine = new Map()
    this.inflight = new Map() // key -> { channel, ts, startedAt, reminded, warned, user }
    this.myThreads = new Set()
    this.notMine = new Set()
    this.seen = new Set()
    this.peerTimes = []
    this.activeWs = null
    this.wsBackoff = 1000
    this.shuttingDown = false
    this.loggedIn = this.initAuth()
  }

  nameRegex(n) {
    const esc = n.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
    return new RegExp(`(^|[^\\w-])@${esc}(?![\\w-])`, 'i')
  }

  idOf(name) {
    for (const [id, v] of this.username) if (v === name) return id
    return null
  }

  async api(method, args = {}, token = this.botToken) {
    for (let i = 0; ; i++) {
      const r = await fetch(`${SLACK_API_BASE}/${method}`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: JSON.stringify(args),
      })
      if (r.status === 429 && i < 4) {
        await new Promise(s => setTimeout(s, 1000 * (+r.headers.get('retry-after') || 2)))
        continue
      }
      const d = await r.json().catch(() => ({ ok: false, error: `http ${r.status}` }))
      if (!d.ok) throw new Error(`${method}: ${d.error}`)
      return d
    }
  }

  async apiGet(method, args = {}) {
    for (let i = 0; ; i++) {
      const r = await fetch(`${SLACK_API_BASE}/${method}?${new URLSearchParams(args)}`, {
        headers: { Authorization: `Bearer ${this.botToken}` },
      })
      if (r.status === 429 && i < 4) {
        await new Promise(s => setTimeout(s, 1000 * (+r.headers.get('retry-after') || 2)))
        continue
      }
      const d = await r.json().catch(() => ({ ok: false, error: `http ${r.status}` }))
      if (!d.ok) throw new Error(`${method}: ${d.error}`)
      return d
    }
  }

  async directory() {
    let users
    try {
      users = []
      for (let cursor = ''; ; ) {
        const d = await this.apiGet('users.list', { limit: 200, ...(cursor ? { cursor } : {}) })
        users.push(...d.members)
        cursor = d.response_metadata?.next_cursor
        if (!cursor) break
      }
    } catch (e) {
      log(this.name, `users.list failed (${e.message}); falling back to channel members`)
      try {
        const ids = new Set()
        const chans = (await this.apiGet('users.conversations', { types: 'public_channel,private_channel', limit: 200 })).channels || []
        for (const c of chans) {
          for (const m of (await this.apiGet('conversations.members', { channel: c.id, limit: 200 })).members || []) ids.add(m)
        }
        users = []
        for (const id of ids) users.push((await this.apiGet('users.info', { user: id })).user)
      } catch (e2) {
        log(this.name, `channel members failed (${e2.message}); using saved cache`)
        return JSON.parse(fs.readFileSync(this.dirCache, 'utf8'))
      }
    }
    try {
      fs.writeFileSync(this.dirCache, JSON.stringify(users.map(u => ({
        id: u.id, name: u.name, real_name: u.real_name, deleted: u.deleted, is_bot: u.is_bot,
        profile: { bot_id: u.profile?.bot_id, real_name: u.profile?.real_name },
      }))), { mode: 0o600 })
    } catch {}
    return users
  }

  async initAuth() {
    for (let wait = 2000; ; wait = Math.min(wait * 2, 30e3)) {
      try {
        const me = await this.api('auth.test')
        this.botUserId = me.user_id
        const users = await this.directory()
        this.allowed.clear(); this.peers.clear(); this.alerters.clear(); this.botIds.clear(); this.username.clear()
        const label = u => u.is_bot ? (u.real_name || u.profile?.real_name || u.name) : u.name
        for (const u of users.filter(u => !u.deleted)) {
          this.username.set(u.id, label(u))
          if (u.is_bot && u.profile?.bot_id) this.botIds.set(u.profile.bot_id, u.id)
          if (!u.is_bot && this.allowedNames.includes(u.name)) this.allowed.set(u.id, u.name)
          if (u.is_bot && this.peerNames.includes(label(u))) this.peers.set(u.id, label(u))
          if (u.is_bot && this.alertNames.some(n => n === label(u) || n === u.name)) this.alerters.set(u.id, label(u))
        }
        log(this.name, `auth ok user=${this.botUserId} allowed=${[...this.allowed.values()]} peers=${[...this.peers.values()]} alerters=${[...this.alerters.values()]}`)
        return
      } catch (e) {
        log(this.name, `auth retry in ${wait / 1000}s: ${e.message}`)
        await new Promise(r => setTimeout(r, wait))
      }
    }
  }

  render(t = '') {
    return t
      .replace(/<@([UW][A-Z0-9]+)(?:\|[^>]*)?>/g, (_, id) => `@${this.username.get(id) || id}`)
      .replace(/<!(channel|here|everyone)(?:\|[^>]*)?>/g, '@$1')
      .replace(/<!subteam\^[A-Z0-9]+\|?([^>]*)>/g, '$1')
      .replace(/<(https?:[^|>]+)\|([^>]+)>/g, '$2 ($1)')
      .replace(/<(https?:[^>]+)>/g, '$1')
      .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&')
  }

  renderRichInline(el) {
    if (!el || typeof el !== 'object') return ''
    if (el.type === 'text') {
      const raw = el.text || ''
      const s = el.style || {}
      if (!raw || (!s.code && !s.bold && !s.italic && !s.strike)) return raw
      const m = raw.match(/^(\s*)([\s\S]*?)(\s*)$/)
      if (!m || !m[2]) return raw
      let inner = m[2]
      if (s.code) inner = `\`${inner}\``
      else {
        if (s.bold) inner = `**${inner}**`
        if (s.italic) inner = `*${inner}*`
        if (s.strike) inner = `~~${inner}~~`
      }
      return `${m[1]}${inner}${m[3]}`
    }
    if (el.type === 'user') return `@${this.username.get(el.user_id) || el.user_id}`
    if (el.type === 'channel') return `#${this.chanName.get(el.channel_id) || el.channel_id}`
    if (el.type === 'usergroup') return `@${el.usergroup_id}`
    if (el.type === 'broadcast') return `@${el.range || 'here'}`
    if (el.type === 'link') return el.text && el.text !== el.url ? `${el.text} (${el.url})` : (el.url || '')
    if (el.type === 'emoji') return `:${el.name}:`
    if (el.type === 'date') return el.fallback || String(el.timestamp || '')
    return ''
  }

  renderRichText(block) {
    const out = []
    for (const el of block?.elements || []) {
      if (el.type === 'rich_text_section') {
        out.push((el.elements || []).map(c => this.renderRichInline(c)).join(''))
      } else if (el.type === 'rich_text_list') {
        const pad = '  '.repeat(el.indent || 0)
        const items = (el.elements || []).map((item, idx) => {
          const prefix = el.style === 'ordered' ? `${idx + 1}. ` : '- '
          const body = (item.elements || []).map(c => this.renderRichInline(c)).join('').trim()
          return `${pad}${prefix}${body}`
        })
        out.push(items.join('\n'))
      } else if (el.type === 'rich_text_preformatted') {
        const code = (el.elements || []).map(c => c.text || this.renderRichInline(c)).join('')
        out.push(`\`\`\`\n${code.replace(/\n$/, '')}\n\`\`\``)
      } else if (el.type === 'rich_text_quote') {
        const q = (el.elements || []).map(c => this.renderRichInline(c)).join('')
        out.push(q.split('\n').map(l => `> ${l}`).join('\n'))
      }
    }
    return out.join('\n')
  }

  renderTableCell(cell) {
    let text = ''
    if (cell?.type === 'raw_text') text = cell.text || ''
    else if (cell?.type === 'rich_text') text = this.renderRichText(cell)
    else if (typeof cell?.text === 'string') text = this.render(cell.text)
    return text.replace(/\r?\n+/g, ' ').replace(/\|/g, '\\|').trim()
  }

  renderTable(block) {
    const rows = Array.isArray(block?.rows) ? block.rows : []
    if (!rows.length) return ''
    const cols = Math.max(...rows.map(r => (Array.isArray(r) ? r.length : 0)))
    if (!cols) return ''
    const fmtRow = r => {
      const cells = []
      for (let i = 0; i < cols; i++) cells.push(this.renderTableCell(r?.[i]))
      return `| ${cells.join(' | ')} |`
    }
    const sep = `| ${Array(cols).fill('---').join(' | ')} |`
    return [fmtRow(rows[0]), sep, ...rows.slice(1).map(fmtRow)].join('\n')
  }

  renderBlocks(blocks = []) {
    const parts = []
    for (const b of blocks) {
      if (!b || typeof b !== 'object') continue
      let chunk = ''
      if (b.type === 'rich_text') chunk = this.renderRichText(b)
      else if (b.type === 'table') chunk = this.renderTable(b)
      else if (b.type === 'header') chunk = `**${this.render(b.text?.text || '')}**`
      else if (b.type === 'section') {
        const segs = []
        if (b.text?.text) segs.push(this.render(b.text.text))
        for (const f of b.fields || []) if (f?.text) segs.push(this.render(f.text))
        chunk = segs.join('\n')
      } else if (b.type === 'context') {
        chunk = (b.elements || []).map(e => this.render(e?.text || '')).filter(Boolean).join(' ')
      } else if (b.type === 'markdown') {
        chunk = this.render(b.text || '')
      } else if (b.type === 'divider') {
        chunk = '---'
      }
      if (chunk && chunk.trim()) parts.push(chunk.replace(/^\n+|\n+$/g, ''))
    }
    return parts.join('\n\n')
  }

  renderMessage(msg) {
    const blocks = msg?.blocks
    if (Array.isArray(blocks) && (blocks.some(b => b?.type === 'table') || !(msg?.text || '').trim())) {
      const rendered = this.renderBlocks(blocks).trim()
      if (rendered) return rendered
    }
    return this.render(msg?.text || '').trim()
  }

  mentionize(t) {
    const parts = t.split(/(```[\s\S]*?```|`[^`\n]*`)/)
    return parts.map((p, i) => i % 2 ? p : p.replace(/(^|[^\w-])@([a-z][\w-]*)(?![\w-])/g, (m, pre, n) => {
      const id = (this.allowedNames.includes(n) || n === this.name || this.peerNames.includes(n)) && this.idOf(n)
      return id ? `${pre}<@${id}>` : m
    })).join('')
  }

  splitMarkdown(md, maxLen = 11000) {
    if (md.length <= maxLen) return [md]
    const chunks = []
    let rest = md
    while (rest.length > maxLen) {
      let cut = rest.lastIndexOf('\n', maxLen)
      if (cut < maxLen * 0.5) cut = rest.lastIndexOf(' ', maxLen)
      if (cut < maxLen * 0.5) cut = maxLen
      chunks.push(rest.slice(0, cut))
      rest = rest.slice(cut).replace(/^\n/, '')
    }
    if (rest.length) chunks.push(rest)
    return chunks
  }

  react(channel, timestamp, name, remove = false) {
    return this.api(remove ? 'reactions.remove' : 'reactions.add', { channel, timestamp, name }).catch(() => {})
  }

  async post(channel, text, thread_ts, username, icon_emoji) {
    let last
    const chunks = this.splitMarkdown(this.mentionize(text), 11000)
    for (const chunk of chunks) {
      const payload = {
        channel,
        markdown_text: chunk,
        ...(thread_ts ? { thread_ts } : {}),
        ...(username ? { username } : {}),
        ...(icon_emoji ? { icon_emoji } : {}),
        unfurl_links: false,
        unfurl_media: false,
      }
      last = await this.api('chat.postMessage', payload)
      this.mine.set(last.ts, { text: this.render(chunk), thread_ts: thread_ts || last.ts })
      if (this.mine.size > 500) this.mine.delete(this.mine.keys().next().value)
    }
    return last
  }

  async upload(channel, files, thread_ts) {
    const done = []
    const filesRoot = fs.realpathSync(this.filesDir)
    for (const f of files.slice(0, 10)) {
      let name, data
      if (f.path) {
        const real = fs.realpathSync(f.path)
        if (!real.startsWith(filesRoot + path.sep)) throw new Error(`attach path must be under ${this.filesDir}`)
        name = f.name || path.basename(real)
        data = fs.readFileSync(real)
      } else if (f.name && typeof f.content === 'string') {
        name = path.basename(f.name)
        data = Buffer.from(f.content, 'utf8')
      } else {
        throw new Error('each file needs {path} or {name, content}')
      }
      const u = await this.apiGet('files.getUploadURLExternal', { filename: name, length: data.length })
      const r = await fetch(u.upload_url, { method: 'POST', body: data })
      if (!r.ok) throw new Error(`upload ${name} -> ${r.status}`)
      done.push({ id: u.file_id, title: name })
    }
    if (done.length) {
      await this.api('files.completeUploadExternal', { files: done, channel_id: channel, ...(thread_ts ? { thread_ts } : {}) })
    }
    return done.length
  }

  async fetchFile(file_id) {
    if (!/^F[A-Z0-9]{6,}$/.test(file_id || '')) throw new Error('bad file_id')
    const { file } = await this.apiGet('files.info', { file: file_id })
    const r = await fetch(file.url_private_download || file.url_private, {
      headers: { Authorization: `Bearer ${this.botToken}` },
    })
    if (!r.ok) throw new Error(`download -> ${r.status}`)
    fs.mkdirSync(path.join(this.filesDir, 'in'), { recursive: true, mode: 0o700 })
    const dest = path.join(this.filesDir, 'in', `${file_id}-${path.basename(file.name || 'file').replace(/[^\w.+-]/g, '_')}`)
    fs.writeFileSync(dest, Buffer.from(await r.arrayBuffer()), { mode: 0o600 })
    return { dest, info: { name: file.name, size: file.size, mime_type: file.mimetype } }
  }

  async channelName(id, isDm) {
    if (!this.chanName.has(id)) {
      this.chanName.set(id, isDm ? 'dm' : (await this.apiGet('conversations.info', { channel: id }).catch(() => ({}))).channel?.name || '?')
    }
    return this.chanName.get(id)
  }

  peerOk() {
    const now = Date.now()
    while (this.peerTimes.length && now - this.peerTimes[0] > 3600e3) this.peerTimes.shift()
    if (this.peerTimes.length >= PEER_LIMIT) return false
    this.peerTimes.push(now)
    return true
  }

  async botUser(bot_id) {
    if (this.botIds.has(bot_id)) return this.botIds.get(bot_id)
    let uid = null
    try {
      const b = (await this.apiGet('bots.info', { bot: bot_id })).bot
      uid = b.user_id || null
      if (!uid && b.app_id) {
        if (!this.appUsers.size) {
          for (const [bid, u] of [...this.botIds]) {
            const a = (await this.apiGet('bots.info', { bot: bid }).catch(() => ({}))).bot?.app_id
            if (a) this.appUsers.set(a, u)
          }
        }
        uid = this.appUsers.get(b.app_id) || null
      }
      if (this.alertNames.includes(b.name)) {
        uid = uid || `app:${b.app_id}`
        this.alerters.set(uid, b.name)
      }
    } catch {}
    this.botIds.set(bot_id, uid)
    return uid
  }

  async inMyThread(channel, root) {
    if (this.myThreads.has(root)) return true
    if (this.notMine.has(root)) return false
    try {
      const d = await this.apiGet('conversations.replies', { channel, ts: root, limit: 200 })
      const m = (d.messages || []).some(q =>
        q.user === this.botUserId ||
        (q.bot_id && this.botIds.get(q.bot_id) === this.botUserId) ||
        this.nameRegex(this.name).test(this.renderMessage(q)) ||
        (this.allowed.has(q.user) && ALL_RE.test(this.renderMessage(q)))
      )
      ;(m ? this.myThreads : this.notMine).add(root)
      return m
    } catch { return false }
  }

  async deliverToOrca(meta, content) {
    const attrs = Object.entries(meta).map(([k, v]) => `${k}="${String(v).replace(/"/g, '&quot;')}"`).join(' ')
    const body = [
      `<channel source="slack" ${attrs}>`,
      content,
      `</channel>`,
      '',
      `Use the \`slack\` MCP tools (\`reply\`, \`react\`, \`fetch_file\`) to respond in Slack (channel_id=${meta.channel_id}, post_id=${meta.post_id}). Plain text in this Orca chat is not posted to Slack. End your turn here with one short summary line followed by a newline and \`NO_REPLY\` (never emit a bare \`NO_REPLY\` alone).`,
    ].join('\n')
    const subject = `slack:${meta.channel} (${meta.kind} from ${meta.user})`
    try {
      const r = await sendWake({
        bot: this.name,
        orca_bot: this.orcaBot,
        server: this.server,
        chat_mode: this.chatMode,
        dedicated_chat_title: this.dedicatedChatTitle,
        subject,
        body,
      })
      log(this.name, `wake ${this.orcaBot} ok=${r?.ok} id=${r?.messageId || '-'} kind=${meta.kind} ch=${meta.channel}`)
    } catch (e) {
      log(this.name, `wake FAILED (${e.message}) kind=${meta.kind} ch=${meta.channel}`)
    }
  }

  async inbound(ev) {
    if (!OK_SUBTYPES.has(ev.subtype)) return
    const uid = ev.user || (ev.bot_id && await this.botUser(ev.bot_id))
    if (!uid || uid === this.botUserId) return
    const fromAllowed = this.allowed.has(uid)
    const fromPeer = this.peers.has(uid)
    const fromAlerter = this.alerters.has(uid)
    if (!fromAllowed && !fromPeer && !fromAlerter) return

    const key = `${ev.channel}:${ev.ts}`
    if (this.seen.has(key)) return
    this.seen.add(key)
    if (this.seen.size > 2000) this.seen.delete(this.seen.keys().next().value)

    const isDm = ev.channel_type === 'im'
    const root = ev.thread_ts && ev.thread_ts !== ev.ts ? ev.thread_ts : undefined
    let text = this.renderMessage(ev)

    if (fromAlerter) {
      if (root) return
      const meta = { channel_id: ev.channel, channel: await this.channelName(ev.channel, false), post_id: ev.ts, user: this.alerters.get(uid), kind: 'alert' }
      const att = (ev.attachments || []).map(a => this.render(a.text || a.fallback || '')).filter(Boolean).join('\n')
      const content = [text, att].filter(Boolean).join('\n')
      if (!content) return
      await this.deliverToOrca(meta, content)
      return
    }

    const mentioned = this.nameRegex(this.name).test(text)
    const namesOthers = [...this.peers.values()].some(n => this.nameRegex(n).test(text))
    const toAll = fromAllowed && (ALL_RE.test(text) || (!isDm && !root && !mentioned && !namesOthers))
    const inThread = fromAllowed && !isDm && !mentioned && !toAll && !namesOthers && !!root && await this.inMyThread(ev.channel, root)
    if (!isDm && !mentioned && !toAll && !inThread) return
    if (fromPeer && isDm) return

    const kind = fromAllowed ? (isDm ? 'dm' : (mentioned ? 'mention' : (toAll ? 'all' : 'thread'))) : 'peer'
    if (!isDm) { const r = root || ev.ts; this.myThreads.add(r); this.notMine.delete(r) }
    if (kind === 'peer' && !this.peerOk()) {
      log(this.name, `drop peer post=${ev.ts} reason=peer-limit from=${this.peers.get(uid)}`)
      return
    }

    if (ev.files?.length) {
      text += `\n[attached files: ${ev.files.map(f => `${f.id} (${f.name}, ${f.size} bytes)`).join(', ')} — use slack fetch_file]`
    }
    if (!text) return

    const user = fromAllowed ? this.allowed.get(uid) : this.peers.get(uid)
    const meta = { channel_id: ev.channel, channel: await this.channelName(ev.channel, isDm), post_id: ev.ts, user, kind }
    if (root) meta.root_id = root

    const inflightKey = fromAllowed ? `${ev.channel}:${root || ev.ts}` : `${ev.channel}:peer:${ev.ts}`
    this.inflight.set(inflightKey, { channel: ev.channel, ts: ev.ts, startedAt: Date.now(), reminded: false, warned: false, user, isPeer: !fromAllowed })
    this.react(ev.channel, ev.ts, 'eyes')
    await this.deliverToOrca(meta, text)
  }

  async reaction(ev, added) {
    const fromAllowed = this.allowed.has(ev.user)
    const fromPeer = this.peers.has(ev.user)
    if (!fromAllowed && !fromPeer) return
    if (ev.item_user !== this.botUserId || ev.item?.type !== 'message') return
    if (fromPeer && (!added || PEER_RECEIPT_EMOJIS.has(ev.reaction))) return
    const { channel, ts } = ev.item
    const who = fromAllowed ? this.allowed.get(ev.user) : this.peers.get(ev.user)
    if (fromPeer && !this.peerOk()) return
    let m = this.mine.get(ts)
    if (!m) {
      const d = await this.apiGet('conversations.history', { channel, latest: ts, inclusive: true, limit: 1 }).catch(() => ({}))
      const q = d.messages?.[0]?.ts === ts ? d.messages[0] : null
      m = q ? { text: this.renderMessage(q), thread_ts: q.thread_ts || ts } : { text: '', thread_ts: ts }
    }
    const snippet = (m.text || '').replace(/\s+/g, ' ').slice(0, 160)
    const meta = {
      channel_id: channel, channel: await this.channelName(channel, channel.startsWith('D')),
      post_id: ts, root_id: m.thread_ts || ts, user: who,
      kind: fromAllowed ? 'reaction' : 'peer-reaction', emoji: ev.reaction, action: added ? 'added' : 'removed',
    }
    await this.deliverToOrca(meta, `${who} ${added ? 'reacted' : 'removed reaction'} :${ev.reaction}: on your post: "${snippet}"`)
  }

  checkReminders() {
    const now = Date.now()
    for (const [k, item] of [...this.inflight]) {
      if (item.isPeer) {
        if (now - item.startedAt > 3600e3) this.inflight.delete(k)
        continue
      }
      const age = now - item.startedAt
      if (!item.reminded && age >= REMIND_MS) {
        item.reminded = true
        this.deliverToOrca(
          { channel_id: item.channel, channel: this.chanName.get(item.channel) || item.channel, post_id: item.ts, user: 'bridge-reminder', kind: 'reminder' },
          `Reminder: ${item.user}'s message (ts=${item.ts}) has been waiting 10 minutes with no reply or :inbox_tray:.`
        )
      } else if (!item.warned && age >= WARN_MS) {
        item.warned = true
        this.post(item.channel, `@${item.user} (bridge notice: ${this.name} has not replied to ts=${item.ts} after 20 minutes).`).catch(() => {})
        this.inflight.delete(k)
      }
    }
  }

  async handleMcp(method, params) {
    if (method === 'ping') return {}
    if (method === 'tools/list') return { tools: this.tools }
    if (method !== 'tools/call') throw new Error(`unknown method ${method}`)
    await this.loggedIn
    const name = params?.name
    const a = params?.arguments || {}

    if (name === 'reply') {
      if (!a.channel_id || !a.text) return { isError: true, content: [{ type: 'text', text: 'reply requires channel_id and text' }] }
      try {
        const r = await this.post(a.channel_id, a.text, a.root_id, a.username, a.icon_emoji)
        const nfiles = Array.isArray(a.files) && a.files.length ? await this.upload(a.channel_id, a.files, a.root_id) : 0
        if (a.root_id) this.myThreads.add(a.root_id)
        const keys = a.root_id
          ? [`${a.channel_id}:${a.root_id}`]
          : [...this.inflight.keys()].filter(k => k.startsWith(`${a.channel_id}:`))
        for (const k of keys) {
          const item = this.inflight.get(k)
          if (!item) continue
          this.inflight.delete(k)
          this.react(a.channel_id, item.ts, 'eyes', true)
          this.react(a.channel_id, item.ts, 'white_check_mark')
        }
        log(this.name, `reply ch=${a.channel_id} ts=${r?.ts} chars=${a.text.length} files=${nfiles} custom=${Boolean(a.username || a.icon_emoji)}`)
        return { content: [{ type: 'text', text: `posted ts=${r?.ts} channel=${a.channel_id} files=${nfiles}` }] }
      } catch (e) {
        log(this.name, `reply FAILED: ${e.message}`)
        return { isError: true, content: [{ type: 'text', text: `reply error: ${e.message}` }] }
      }
    }

    if (name === 'react') {
      if (!a.channel_id || !a.post_id || !a.emoji) return { isError: true, content: [{ type: 'text', text: 'react requires channel_id, post_id, emoji' }] }
      try {
        await this.api(a.remove ? 'reactions.remove' : 'reactions.add', { channel: a.channel_id, timestamp: a.post_id, name: a.emoji.replace(/^:|:$/g, '') })
        if (!a.remove && a.emoji.replace(/^:|:$/g, '') === 'inbox_tray') {
          for (const [k, item] of [...this.inflight]) {
            if (item.channel === a.channel_id && item.ts === a.post_id) this.inflight.delete(k)
          }
        }
        return { content: [{ type: 'text', text: `${a.remove ? 'removed' : 'added'} :${a.emoji}: on ${a.channel_id}/${a.post_id}` }] }
      } catch (e) {
        return { isError: true, content: [{ type: 'text', text: `react error: ${e.message}` }] }
      }
    }

    if (name === 'fetch_file') {
      try {
        const { dest, info } = await this.fetchFile(a.file_id)
        return { content: [{ type: 'text', text: `saved ${info.name} (${info.size} bytes, ${info.mime_type}) to ${dest}` }] }
      } catch (e) {
        return { isError: true, content: [{ type: 'text', text: `fetch_file error: ${e.message}` }] }
      }
    }

    if (name === 'read_channel') {
      if (!a.channel_id) return { isError: true, content: [{ type: 'text', text: 'read_channel requires channel_id' }] }
      try {
        const limit = Math.max(1, Math.min(50, Number(a.limit) || 15))
        const d = await this.apiGet('conversations.history', { channel: a.channel_id, limit })
        const lines = (d.messages || []).reverse().map(m => {
          const who = m.user ? (this.username.get(m.user) || m.user) : (m.username || m.bot_id || 'bot')
          return `[${m.ts}] ${who}: ${this.renderMessage(m)}`
        })
        return { content: [{ type: 'text', text: lines.join('\n') || '(empty)' }] }
      } catch (e) {
        return { isError: true, content: [{ type: 'text', text: `read_channel error: ${e.message}` }] }
      }
    }

    if (name === 'list_channels') {
      try {
        const d = await this.apiGet('users.conversations', { types: 'public_channel,private_channel,im', limit: 200 })
        const lines = (d.channels || []).map(c => {
          const label = c.is_im ? `dm:${this.username.get(c.user) || c.user}` : `#${c.name}`
          return `${c.id}\t${label}`
        })
        return { content: [{ type: 'text', text: lines.join('\n') || '(none)' }] }
      } catch (e) {
        return { isError: true, content: [{ type: 'text', text: `list_channels error: ${e.message}` }] }
      }
    }

    return { isError: true, content: [{ type: 'text', text: `unknown tool ${name}` }] }
  }

  async connect() {
    if (this.shuttingDown) return
    await this.loggedIn
    let url
    try {
      url = (await this.api('apps.connections.open', {}, this.appToken)).url
    } catch (e) {
      log(this.name, `socket open failed (${e.message}); retry in ${this.wsBackoff / 1000}s`)
      setTimeout(() => this.connect(), this.wsBackoff)
      this.wsBackoff = Math.min(this.wsBackoff * 2, 60e3)
      return
    }
    const ws = new WebSocket(url)
    this.activeWs = ws
    let closed = false
    const again = why => {
      if (closed) return
      closed = true
      if (this.activeWs === ws) this.activeWs = null
      try { ws.close() } catch {}
      if (this.shuttingDown) return
      log(this.name, `socket closed (${why}); retry in ${this.wsBackoff / 1000}s`)
      setTimeout(() => this.connect(), this.wsBackoff)
      this.wsBackoff = Math.min(this.wsBackoff * 2, 60e3)
    }
    ws.onmessage = e => {
      let m
      try { m = JSON.parse(e.data) } catch { return }
      if (m.envelope_id) ws.send(JSON.stringify({ envelope_id: m.envelope_id }))
      if (m.type === 'hello') { this.wsBackoff = 1000; log(this.name, 'socket connected'); return }
      if (m.type === 'disconnect') return again(`disconnect ${m.reason || ''}`)
      if (m.type !== 'events_api') return
      const ev = m.payload?.event || {}
      if (ev.type === 'message') this.inbound(ev).catch(err => log(this.name, `inbound error: ${err.message}`))
      if (ev.type === 'reaction_added' || ev.type === 'reaction_removed') {
        this.reaction(ev, ev.type === 'reaction_added').catch(err => log(this.name, `reaction error: ${err.message}`))
      }
    }
    ws.onclose = () => again('close')
    ws.onerror = () => again('error')
  }

  stop() {
    this.shuttingDown = true
    try { this.activeWs?.close() } catch {}
  }
}

// ---------------------------------------------------------------- Main --------------------------------
const cfg = JSON.parse(fs.readFileSync(CONFIG_PATH, 'utf8'))
const defaults = cfg.defaults || {}
const botDefs = cfg.bots || []
const allNames = botDefs.map(b => b.name)
const bots = new Map()

for (const def of botDefs) {
  const b = new SlackBot(def, defaults, allNames)
  bots.set(def.name, b)
  b.connect()
}

try { fs.unlinkSync(MCP_SOCK) } catch {}
const server = net.createServer(conn => {
  let buf = ''
  conn.on('data', chunk => {
    buf += chunk.toString('utf8')
    for (let nl; (nl = buf.indexOf('\n')) !== -1; ) {
      const line = buf.slice(0, nl).trim()
      buf = buf.slice(nl + 1)
      if (!line) continue
      ;(async () => {
        let req
        try { req = JSON.parse(line) } catch { return }
        const bot = bots.get(req.bot)
        if (!bot) {
          conn.write(JSON.stringify({ id: req.id, error: { code: -32602, message: `unknown bot ${req.bot}` } }) + '\n')
          return
        }
        try {
          const result = await bot.handleMcp(req.method, req.params)
          conn.write(JSON.stringify({ id: req.id, result }) + '\n')
        } catch (e) {
          conn.write(JSON.stringify({ id: req.id, error: { code: -32603, message: e.message } }) + '\n')
        }
      })()
    }
  })
})
server.listen(MCP_SOCK, () => {
  try { fs.chmodSync(MCP_SOCK, 0o600) } catch {}
  log('bridge', `listening on ${MCP_SOCK} for bots=[${allNames.join(',')}]`)
})

const reminderTimer = setInterval(() => {
  for (const b of bots.values()) b.checkReminders()
}, 30e3)

function shutdown(sig) {
  log('bridge', `shutting down (${sig})`)
  clearInterval(reminderTimer)
  for (const b of bots.values()) b.stop()
  try { server.close() } catch {}
  try { fs.unlinkSync(MCP_SOCK) } catch {}
  process.exit(0)
}
process.on('SIGTERM', () => shutdown('SIGTERM'))
process.on('SIGINT', () => shutdown('SIGINT'))
