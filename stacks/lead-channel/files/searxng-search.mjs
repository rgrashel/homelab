#!/usr/bin/env node
// Minimal stdio MCP server exposing a web search tool backed by SearXNG.
// No dependencies. Configure the instance with SEARXNG_URL.
import { createInterface } from 'node:readline'

const BASE_URL = (process.env.SEARXNG_URL || 'https://searxng.tail6fa71e.ts.net').replace(/\/+$/, '')
const TIMEOUT_MS = 30_000
const DEFAULT_RESULTS = 10
const MAX_RESULTS = 50

const SEARCH_TOOL = {
  name: 'search',
  description:
    'Search the web via the SearXNG metasearch instance. Use this for any web search: current events, documentation, facts that may be newer than your training data. Returns titles, URLs and snippets; fetch a URL separately to read the full page.',
  inputSchema: {
    type: 'object',
    properties: {
      query: { type: 'string', description: 'The search query' },
      max_results: {
        type: 'integer',
        description: `Number of results to return (default ${DEFAULT_RESULTS}, max ${MAX_RESULTS})`,
        minimum: 1,
        maximum: MAX_RESULTS,
      },
      time_range: {
        type: 'string',
        enum: ['day', 'week', 'month', 'year'],
        description: 'Only return results from this recent period',
      },
      categories: {
        type: 'string',
        description: 'Comma-separated SearXNG categories, e.g. "general", "news", "it", "science"',
      },
      language: { type: 'string', description: 'Language code, e.g. "en" or "de"' },
      pageno: { type: 'integer', description: 'Result page number (default 1)', minimum: 1 },
    },
    required: ['query'],
  },
}

async function search(args) {
  const query = typeof args?.query === 'string' ? args.query.trim() : ''
  if (!query) throw new Error('query is required')

  const params = new URLSearchParams({ q: query, format: 'json' })
  if (args.time_range) params.set('time_range', args.time_range)
  if (args.categories) params.set('categories', args.categories)
  if (args.language) params.set('language', args.language)
  if (args.pageno) params.set('pageno', String(args.pageno))

  const res = await fetch(`${BASE_URL}/search?${params}`, {
    headers: { Accept: 'application/json' },
    signal: AbortSignal.timeout(TIMEOUT_MS),
  })
  if (!res.ok) {
    const hint = res.status === 403 ? ' (is "json" enabled under search.formats in settings.yml?)' : ''
    throw new Error(`SearXNG returned HTTP ${res.status}${hint}`)
  }
  const data = await res.json()

  const limit = Math.min(Math.max(Number(args.max_results) || DEFAULT_RESULTS, 1), MAX_RESULTS)
  const results = (data.results || []).slice(0, limit)

  const lines = []
  for (const answer of data.answers || []) {
    lines.push(`Answer: ${typeof answer === 'string' ? answer : answer.answer}`, '')
  }
  for (const box of data.infoboxes || []) {
    if (box.content) lines.push(`${box.infobox}: ${box.content}`, '')
  }
  if (results.length === 0) {
    lines.push(`No results for "${query}".`)
    const failed = (data.unresponsive_engines || []).map(e => e.join(': '))
    if (failed.length) lines.push(`Unresponsive engines: ${failed.join(', ')}`)
  }
  results.forEach((r, i) => {
    lines.push(`${i + 1}. ${r.title || '(no title)'}`, `   ${r.url}`)
    if (r.publishedDate) lines.push(`   Published: ${r.publishedDate}`)
    if (r.content) lines.push(`   ${r.content}`)
    lines.push('')
  })
  if (data.suggestions?.length) lines.push(`Suggestions: ${data.suggestions.join(', ')}`)
  return lines.join('\n').trim()
}

function send(message) {
  process.stdout.write(JSON.stringify(message) + '\n')
}

async function handle(msg) {
  const { id, method, params } = msg
  // Notifications carry no id and expect no reply.
  if (id === undefined) return

  switch (method) {
    case 'initialize':
      return send({
        jsonrpc: '2.0',
        id,
        result: {
          protocolVersion: params?.protocolVersion || '2024-11-05',
          capabilities: { tools: {} },
          serverInfo: { name: 'searxng', version: '1.0.0' },
        },
      })
    case 'ping':
      return send({ jsonrpc: '2.0', id, result: {} })
    case 'tools/list':
      return send({ jsonrpc: '2.0', id, result: { tools: [SEARCH_TOOL] } })
    case 'tools/call': {
      if (params?.name !== SEARCH_TOOL.name) {
        return send({ jsonrpc: '2.0', id, error: { code: -32602, message: `Unknown tool: ${params?.name}` } })
      }
      try {
        const text = await search(params.arguments)
        return send({ jsonrpc: '2.0', id, result: { content: [{ type: 'text', text }] } })
      } catch (err) {
        const text = `Search failed (${BASE_URL}): ${err.cause?.message || err.message}`
        return send({ jsonrpc: '2.0', id, result: { content: [{ type: 'text', text }], isError: true } })
      }
    }
    default:
      return send({ jsonrpc: '2.0', id, error: { code: -32601, message: `Method not found: ${method}` } })
  }
}

const pending = new Set()
const rl = createInterface({ input: process.stdin })
rl.on('line', line => {
  if (!line.trim()) return
  let msg
  try {
    msg = JSON.parse(line)
  } catch {
    return send({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error' } })
  }
  const p = handle(msg).finally(() => pending.delete(p))
  pending.add(p)
})
// Let in-flight searches finish before exiting when stdin closes.
rl.on('close', () => Promise.allSettled(pending).then(() => process.exit(0)))
