// Which Codex thread is the lead's main thread, and which copy of codex-inbox.mjs may read the inbox.
// shirelto-lead's report 2026-12-22: from 04:19 to 05:08Z the inbox picked the first rollout file Codex had open, which
// belonged to a finished subagent ("Hegel"), and Codex refused every delivery ("direct app-server input is not allowed
// for unloaded spawned sub-agents"). Codex also started extra copies of the inbox (one per MCP start, e.g. for subagent
// threads) that read the same inbox at once. Fixes:
//   mainSession(): only a thread whose rollout header says it is not a subagent (Codex 0.179.0 writes
//     thread_source "user" / source "cli" for the main thread, thread_source "subagent" plus parent_thread_id for a
//     spawned one). With only subagent files open it follows parent_thread_id to the top; it never returns a subagent.
//   inboxReader(): the oldest live copy of this script under the same Codex process reads the inbox; the others stand by
//     and take over when it exits.
import fs from 'node:fs'
import path from 'node:path'

const ROLLOUT = /\/sessions\/(?:.*\/)?rollout-.*-([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.jsonl$/
const stat = pid => { try { return fs.readFileSync(`/proc/${pid}/stat`, 'utf8').replace(/^.*\) /, '').split(' ') } catch { return null } }
const parentOf = pid => +(stat(pid)?.[1] || 0)
const startOf = pid => +(stat(pid)?.[19] ?? Infinity)

function rolloutFiles(pid) {
  let fds = []; try { fds = fs.readdirSync(`/proc/${pid}/fd`) } catch { return [] }
  const out = new Set()
  for (const fd of fds) { let t = ''; try { t = fs.readlinkSync(`/proc/${pid}/fd/${fd}`) } catch {}; if (ROLLOUT.test(t)) out.add(t) }
  return [...out]
}

// The rollout's first line (session_meta); it never changes, so a parsed header is cached.
const headers = new Map()
function header(file) {
  if (headers.has(file)) return headers.get(file)
  let fd; try { fd = fs.openSync(file, 'r') } catch { return null }
  try {
    const chunks = [], b = Buffer.alloc(65536)
    for (let pos = 0, total = 0; total < 16 << 20;) {
      const n = fs.readSync(fd, b, 0, b.length, pos); if (!n) return null           // header not complete yet
      const i = b.subarray(0, n).indexOf(10)
      chunks.push(Buffer.from(b.subarray(0, i < 0 ? n : i))); pos += n; total += n
      if (i >= 0) break
    }
    const d = JSON.parse(Buffer.concat(chunks).toString('utf8')), p = d.payload || {}
    if (d.type !== 'session_meta' || !p.id) return null
    const spawn = p.source?.subagent?.thread_spawn
    const h = { id: p.id, sub: p.thread_source === 'subagent' || !!p.source?.subagent, parent: p.parent_thread_id || spawn?.parent_thread_id || null }
    headers.set(file, h); return h
  } catch { return null } finally { fs.closeSync(fd) }
}

// A rollout file by thread id, newest day directories first.
function findRollout(root, id) {
  const walk = dir => {
    let es = []; try { es = fs.readdirSync(dir, { withFileTypes: true }) } catch { return null }
    for (const e of es.filter(e => e.isFile())) if (e.name.endsWith(`-${id}.jsonl`)) return path.join(dir, e.name)
    for (const e of es.filter(e => e.isDirectory()).sort((a, b) => b.name.localeCompare(a.name))) { const f = walk(path.join(dir, e.name)); if (f) return f }
    return null
  }
  return walk(root)
}

// { id, file } of the main thread of the Codex process above us, or null (no session yet, or headers not readable yet).
export function mainSession() {
  for (let pid = process.ppid, n = 0; pid > 1 && n < 6; n++, pid = parentOf(pid)) {
    const files = rolloutFiles(pid)
    if (!files.length) continue
    const mtime = f => { try { return fs.statSync(f).mtimeMs } catch { return 0 } }
    const mains = files.filter(f => header(f) && !header(f).sub).sort((a, b) => mtime(b) - mtime(a))
    if (mains.length) return { id: header(mains[0]).id, file: mains[0] }
    for (const f of files) {
      let h = header(f), file = f
      const root = f.slice(0, f.indexOf('/sessions/') + '/sessions'.length)
      for (let k = 0; h?.sub && h.parent && k < 5; k++) { file = findRollout(root, h.parent); h = file ? header(file) : { id: h.parent, sub: false } }
      if (h && !h.sub) return { id: h.id, file: file && header(file)?.id === h.id ? file : null }
    }
    return null
  }
  return null
}

// pid of the copy of this script that reads the inbox: the oldest live one with the same parent (the Codex process).
export function inboxReader(script = process.argv[1]) {
  const me = process.pid, parent = process.ppid, name = path.basename(script || '')
  let best = me, bestStart = startOf(me)
  let pids = []; try { pids = fs.readdirSync('/proc').filter(d => /^\d+$/.test(d)).map(Number) } catch { return me }
  for (const pid of pids) {
    if (pid === me || parentOf(pid) !== parent) continue
    let args = []; try { args = fs.readFileSync(`/proc/${pid}/cmdline`, 'utf8').split('\0') } catch { continue }
    if (!args.some(a => a && path.basename(a) === name)) continue
    const s = startOf(pid)
    if (s < bestStart || (s === bestStart && pid < best)) { best = pid; bestStart = s }
  }
  return best
}
