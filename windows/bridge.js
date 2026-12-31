'use strict'
// Meow for Windows: the connection to Claude Code.
// Claude Code posts each event to this program (its "http" hooks), with no script in between. A permission request is
// held open until it is answered here. Nothing leaves the computer: it listens on 127.0.0.1 only and calls no one.
const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const crypto = require('node:crypto')

const PORT = 47824
// (SessionStart takes no http hooks: a session is first heard of at its first message.)
const PLAIN = ['UserPromptSubmit', 'Notification', 'Stop', 'StopFailure', 'SessionEnd']
const MATCHED = ['PreToolUse', 'PostToolUse', 'PostToolUseFailure']
const DAY = 86400

const configFolder = () => process.env.CLAUDE_CONFIG_DIR || path.join(os.homedir(), '.claude')

/** Hears what Claude Code sends. onEvent(event) for each; onAsk(event, answer) for a permission request. */
class Bridge {
  constructor({ port = PORT, secret, onEvent = () => {}, onAsk = null, onGone = () => {} }) {
    Object.assign(this, { port, secret, onEvent, onAsk, onGone })
    this.held = new Set()
    this.server = http.createServer((req, res) => this.receive(req, res))
    this.server.requestTimeout = 0 // (a request may be held for as long as it waits for its answer)
  }

  start() {
    return new Promise((done, failed) => {
      this.server.once('error', failed)
      this.server.listen(this.port, '127.0.0.1', () => { this.port = this.server.address().port; done(this) })
    })
  }

  /** Lets every held request go without an answer: then Claude's own question counts. */
  stop() {
    for (const res of this.held) res.end()
    this.held.clear()
    return new Promise(done => { this.server.close(done); this.server.closeIdleConnections() })
  }

  /** Only Claude Code on this computer knows the secret. A web page does not, nor can it use a name of its own. */
  allowed(req) {
    const host = (req.headers.host || '').replace(/:\d+$/, '')
    const given = Buffer.from(String(req.headers['x-meow'] || '')), wanted = Buffer.from(this.secret)
    return req.method === 'POST' && host === '127.0.0.1' && !req.headers.origin &&
      given.length === wanted.length && crypto.timingSafeEqual(given, wanted)
  }

  receive(req, res) {
    if (!this.allowed(req)) { res.writeHead(403).end(); req.resume(); return }
    const parts = []
    let size = 0
    req.on('data', part => { size += part.length; if (size > 16 << 20) req.destroy(); else parts.push(part) })
    req.on('error', () => {})
    req.on('end', () => {
      let event
      try { event = JSON.parse(Buffer.concat(parts).toString('utf8')) } catch { res.writeHead(400).end(); return }
      const from = String(req.headers['x-entrypoint'] || '') // (where the session runs: a terminal, the Claude app)
      this.onEvent(event, from)
      if (event.hook_event_name !== 'PermissionRequest' || !this.onAsk) { res.writeHead(200).end(); return }
      this.held.add(res)
      res.on('close', () => { if (this.held.delete(res)) this.onGone(event) }) // (answered in Claude, or stopped)
      // `decision`: { behavior: 'allow' } or 'deny', or null to leave it to Claude's own question.
      this.onAsk(event, decision => {
        if (!this.held.delete(res)) return false
        const body = decision ? JSON.stringify({ hookSpecificOutput: { hookEventName: 'PermissionRequest', decision } }) : ''
        res.writeHead(200, { 'Content-Type': 'application/json' }).end(body)
        return true
      }, from)
    })
  }
}

// MARK: Claude Code's settings

const isOurs = hook => hook.type === 'http' && !!hook.headers && 'X-Meow' in hook.headers

/** The settings with Meow's hooks taken out, and everything else as it was. */
function without(settings) {
  const hooks = {}
  for (const [event, groups] of Object.entries(settings.hooks || {})) {
    const kept = groups.map(g => ({ ...g, hooks: (g.hooks || []).filter(h => !isOurs(h)) }))
      .filter((g, i) => g.hooks.length || !(groups[i].hooks || []).length)
    if (kept.length || !groups.length) hooks[event] = kept
  }
  const { hooks: _, ...rest } = settings
  return Object.keys(hooks).length || (settings.hooks && !Object.keys(settings.hooks).length) ? { ...rest, hooks } : rest
}

function withHooks(settings, { port = PORT, secret }) {
  const all = without(settings)
  all.hooks = { ...all.hooks }
  const add = (event, where, timeout, matcher) => {
    const hook = { type: 'http', url: `http://127.0.0.1:${port}/${where}`, timeout,
      headers: { 'X-Meow': secret, 'X-Entrypoint': '$CLAUDE_CODE_ENTRYPOINT' }, allowedEnvVars: ['CLAUDE_CODE_ENTRYPOINT'] }
    all.hooks[event] = [...(all.hooks[event] || []), matcher ? { matcher, hooks: [hook] } : { hooks: [hook] }]
  }
  for (const event of PLAIN) add(event, 'event', 5)
  for (const event of MATCHED) add(event, 'event', 5, '*')
  add('PermissionRequest', 'ask', DAY, '*')
  return all
}

/** Changes settings.json, keeping a copy of the file as it was before Meow. A file it cannot read stays untouched. */
function change(folder, how) {
  const file = path.join(folder, 'settings.json')
  const text = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : ''
  const settings = text.trim() ? JSON.parse(text.replace(/^\uFEFF/, '')) : {} // (Windows editors may add the mark)
  if (text && !fs.existsSync(file + '.before-meow')) fs.writeFileSync(file + '.before-meow', text)
  fs.mkdirSync(folder, { recursive: true })
  fs.writeFileSync(file + '.meow-new', JSON.stringify(how(settings), null, 2) + '\n', { mode: 0o600 })
  fs.renameSync(file + '.meow-new', file)
}

/** 'connected', 'none', or 'old': there are lines of Meow's, for another port or secret, or not all of them. */
function standing({ port, secret }, folder = configFolder()) {
  const file = path.join(folder, 'settings.json')
  if (!fs.existsSync(file)) return 'none'
  const settings = JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '') || '{}')
  const found = Object.values(settings.hooks || {}).flat().flatMap(g => g.hooks || []).filter(isOurs)
  if (!found.length) return 'none'
  const right = found.filter(h => h.headers['X-Meow'] === secret && h.url.startsWith(`http://127.0.0.1:${port}/`))
  return right.length === found.length && found.length === PLAIN.length + MATCHED.length + 1 ? 'connected' : 'old'
}

const newSecret = () => crypto.randomBytes(24).toString('hex')
const connect = (options, folder = configFolder()) => change(folder, settings => withHooks(settings, options))
const disconnect = (folder = configFolder()) => change(folder, without)

module.exports = { Bridge, connect, disconnect, standing, newSecret, configFolder, PORT }
