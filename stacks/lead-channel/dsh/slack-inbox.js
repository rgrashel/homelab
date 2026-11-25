/**
 * slack-inbox: delivers a dsh lead's Slack messages into its one lead Session (homelab stack lead-channel, Rick
 * 2026-11-25: ui-design-lead on the DeepSeek Harness, same pattern as the Claude leads).
 *
 * The Slack side is slack-lead.mjs: `listen` (lead-inbox@<lead>.service) classifies Rick's and the other leads' messages
 * with the same rules as the Claude bridge, marks them 👀 and writes each one as a file into <state>/inbox; `mcp` is the
 * `slack` MCP server (reply, fetch_file) dsh starts from the patch. This plugin, loaded by the lead's `dsh web` Host,
 * claims the inbox files (atomic rename into claimed/) and hands them to the lead Session's live Agent the way dsh's own
 * Schedule does: followup() when the Agent is idle (starts a turn), steer() while it works (taken in at its next step).
 *
 * Zero-dependency ESM (profile-local plugins cannot import dsh packages). Config:
 *   stateDir     the lead's state folder (inbox/, claimed/, session-id, slack-inbox.log)     required
 *   cwd          the lead's folder, the Session's working directory                          required
 *   title        Session title, default "<lead> (Slack)"
 *   pollMs       inbox poll interval, default 500
 *   preset       permission preset pinned on the lead Session, default "auto" (dsh's Auto review: every tool call is
 *                judged first, allowed calls run with full access; the dsh counterpart of the Claude leads' auto mode)
 *   approval     approval policy after the preset, default "never" (a refused call stays refused; nobody is asked)
 * Rick's own messages (kinds dm, mention, all, thread, reaction) enter as source kind "user", which Auto review treats as
 * the user's instruction; other leads' messages and alerts enter as kind "slack" (facts, not authority).
 */
import { randomUUID } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'

export const name = 'slack-inbox'
export const inject = ['sessionController', 'sessions']

const freeze = o => { Object.values(o).forEach(v => { if (v && typeof v === 'object') freeze(v) }); return Object.freeze(o) }

export function apply(ctx, config) {
  const state = config?.stateDir
  const cwd = config?.cwd
  if (!state || !cwd) throw new Error('slack-inbox: stateDir and cwd are required')
  const inbox = path.join(state, 'inbox'), claimed = path.join(state, 'claimed'), idFile = path.join(state, 'session-id')
  for (const d of [inbox, claimed]) fs.mkdirSync(d, { recursive: true })
  const pollMs = Number(config?.pollMs ?? 500)
  const log = s => { try { fs.appendFileSync(path.join(state, 'slack-inbox.log'), `${new Date().toISOString()} ${s}\n`) } catch {} }

  let sessionId = null
  try { sessionId = fs.readFileSync(idFile, 'utf8').trim() || null } catch {}
  let busy = false, stopped = false

  async function agentFor() {
    const controller = ctx.sessionController
    if (!sessionId) {
      const id = `session-${randomUUID()}`
      await controller.create({ sessionId: id, cwd })
      sessionId = id
      fs.writeFileSync(idFile, `${id}\n`)
      log(`created session ${id} cwd=${cwd}`)
      const resolved = await controller.resolveAgent(id)
      if ('error' in resolved) throw resolved.error
      try { ctx.get('sessionTitle')?.rename(resolved.agent.session, config?.title || `${path.basename(cwd)} (Slack)`) } catch {}
      return pin(resolved.agent)
    }
    const resolved = await controller.resolveAgent(sessionId)
    if ('error' in resolved) throw resolved.error
    return pin(resolved.agent)
  }

  // Pin the lead's permission once per Host start (set() appends nothing when the preset is already in effect).
  let pinned = false
  function pin(agent) {
    if (pinned) return agent
    const presets = ctx.get('permissionPresets'), approval = ctx.get('approval')
    const preset = config?.preset ?? 'auto', policy = config?.approval ?? 'never'
    presets.apply(agent.session, preset, p => approval.setPolicy(agent, p))
    approval.setPolicy(agent, policy)
    pinned = true
    log(`permission preset=${presets.current(agent.session)} approval=${policy}`)
    return agent
  }

  const RICK_KINDS = new Set(['dm', 'mention', 'all', 'thread', 'reaction'])

  async function drain() {
    if (busy || stopped) return
    let names
    try { names = fs.readdirSync(inbox).filter(n => n.endsWith('.msg')).sort() } catch { return }
    if (!names.length) return
    busy = true
    try {
      const items = []
      for (const n of names) {
        const dst = path.join(claimed, n)
        try { fs.renameSync(path.join(inbox, n), dst) } catch { continue }
        const kind = n.replace(/\.msg$/, '').split('-').slice(2).join('-')
        items.push({ text: fs.readFileSync(dst, 'utf8').trim(), source: RICK_KINDS.has(kind) ? 'user' : 'slack' })
      }
      if (!items.length) return
      const agent = await agentFor()
      const modes = []
      for (const it of items) {
        const message = freeze({ content: [{ type: 'text', text: it.text }], source: { kind: it.source }, role: 'user', id: randomUUID() })
        const mode = agent.status === 'idle' ? 'followup' : 'steer'
        agent[mode](message)
        modes.push(`${mode}/${it.source}`)
      }
      const ok = await ctx.sessions.flush(agent.session)
      log(`delivered ${items.length} message(s) [${modes.join(' ')}] to ${sessionId} flushed=${ok}`)
    } catch (e) {
      log(`delivery failed: ${e?.stack || e}`)
    } finally {
      busy = false
    }
  }

  // Old claimed files (a week) are only for debugging.
  try {
    for (const n of fs.readdirSync(claimed)) {
      const p = path.join(claimed, n)
      if (Date.now() - fs.statSync(p).mtimeMs > 7 * 86400e3) fs.rmSync(p)
    }
  } catch {}
  // The lead's own Slack tools (reply, fetch_file) skip Auto review, as a Claude lead's Slack channel tools never prompt:
  // answering on Slack is how a lead works, and the reviewer counts a post as an external write that only Rick may
  // authorize, so it refused the lead's replies to other leads (2026-11-25 17:40Z). Every other call is still reviewed.
  // Registered first in the pre-execute waterfall (prepend; this row is loaded after auto-review's).
  ctx.on('tools/pre-execute', (exec, next) =>
    typeof exec?.name === 'string' && exec.name.startsWith('mcp__slack__') ? Promise.resolve({ kind: 'allow' }) : next(), { prepend: true })

  const timer = setInterval(() => { drain() }, pollMs)
  log(`started state=${state} cwd=${cwd} session=${sessionId || 'none yet'}`)
  ctx.on('dispose', () => { stopped = true; clearInterval(timer); log('stopped') })
}
