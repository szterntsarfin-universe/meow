'use strict'
// Proves that the real Claude Code can ask and Meow can answer. No login and no tokens: a stand-in for the model, on
// this computer, always asks to run one harmless command that writes a small file. Everything is in a temporary folder.
//   node windows/test/prove.js <path to claude>
const http = require('node:http')
const net = require('node:net')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { spawn, spawnSync } = require('node:child_process')
const { Bridge, connect, disconnect, newSecret } = require('../bridge')

const claude = process.argv[2]
const version = String(spawnSync(claude, ['--version']).stdout).trim()
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'meow prove ')) // (with a space, as in many Windows user names)
let failures = 0
const check = (name, ok, more = '') => { if (!ok) failures++; console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${ok || !more ? '' : '\n      ' + more}`) }
const listen = server => new Promise(done => server.listen(0, '127.0.0.1', () => done(server.address().port)))
const wait = ms => new Promise(done => setTimeout(done, ms))

const COMMAND = `node -e "require('fs').writeFileSync('ran.txt','yes')"`
const model = http.createServer((req, res) => {
  let text = ''
  req.on('data', part => { text += part })
  req.on('end', () => {
    let ask = {}
    try { ask = JSON.parse(text) } catch {}
    if (!req.url.startsWith('/v1/messages')) { res.writeHead(404, { 'Content-Type': 'application/json' }).end('{}'); return }
    if (req.url.includes('count_tokens')) { res.writeHead(200, { 'Content-Type': 'application/json' }).end('{"input_tokens":10}'); return }
    const shell = ['Bash', 'PowerShell'].find(name => (ask.tools || []).some(t => t.name === name))
    const answered = JSON.stringify(ask.messages || []).includes('"tool_result"')
    const block = shell && !answered
      ? { type: 'tool_use', id: 'toolu_meow1', name: shell, input: { command: COMMAND, description: 'Write a small test file' } }
      : { type: 'text', text: 'Done.' }
    const stop = block.type === 'tool_use' ? 'tool_use' : 'end_turn'
    const message = { id: 'msg_meow', type: 'message', role: 'assistant', model: ask.model, content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 10, output_tokens: 5 } }
    if (!ask.stream) { res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({ ...message, content: [block], stop_reason: stop })); return }
    res.writeHead(200, { 'Content-Type': 'text/event-stream' })
    const send = (type, data) => res.write(`event: ${type}\ndata: ${JSON.stringify({ type, ...data })}\n\n`)
    send('message_start', { message })
    send('content_block_start', { index: 0, content_block: block.type === 'text' ? { type: 'text', text: '' } : { ...block, input: {} } })
    send('content_block_delta', { index: 0, delta: block.type === 'text' ? { type: 'text_delta', text: block.text } : { type: 'input_json_delta', partial_json: JSON.stringify(block.input) } })
    send('content_block_stop', { index: 0 })
    send('message_delta', { delta: { stop_reason: stop, stop_sequence: null }, usage: { output_tokens: 5 } })
    send('message_stop', {})
    res.end()
  })
})

/** A proxy, as many offices have: it passes requests on, and notes what it was shown. */
const seen = []
const proxy = http.createServer((req, res) => {
  const parts = []
  req.on('data', part => parts.push(part))
  req.on('end', () => {
    seen.push(req.url)
    let to
    try { to = new URL(req.url) } catch { res.writeHead(400).end(); return }
    const on = http.request(to, { method: req.method, headers: req.headers }, back => { res.writeHead(back.statusCode, back.headers); back.pipe(res) })
    on.on('error', () => res.writeHead(502).end())
    on.end(Buffer.concat(parts))
  })
})
proxy.on('connect', (req, socket) => { seen.push(req.url); socket.end('HTTP/1.1 403 Forbidden\r\n\r\n') })

/** One run of Claude Code in a folder of its own. */
async function run(name, modelPort, config, extra = {}) {
  const cwd = path.join(root, name)
  fs.mkdirSync(cwd, { recursive: true })
  const env = {}
  // (Nothing of this computer's own Claude, login or proxy comes along.)
  for (const [key, value] of Object.entries(process.env)) if (!/^(CLAUDE|ANTHROPIC|GITHUB|GH_|ACTIONS|MEOW)|_proxy$/i.test(key)) env[key] = value
  Object.assign(env, { CLAUDE_CONFIG_DIR: config, ANTHROPIC_BASE_URL: `http://127.0.0.1:${modelPort}`, ANTHROPIC_API_KEY: 'not-a-key',
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC: '1', DISABLE_AUTOUPDATER: '1' }, extra)
  const start = Date.now(), child = spawn(claude, ['-p', 'Please write the test file.', '--permission-mode', 'default'], { cwd, env, stdio: ['ignore', 'pipe', 'pipe'] })
  let out = ''
  child.stdout.on('data', d => { out += d }); child.stderr.on('data', d => { out += d })
  const timer = setTimeout(() => child.kill(), 45000)
  const code = await new Promise(done => { child.on('close', done); child.on('error', e => { out += e; done(-1) }) })
  clearTimeout(timer)
  return { code, out: out.slice(-600), ran: fs.existsSync(path.join(cwd, 'ran.txt')), took: Date.now() - start }
}

const post = (port, headers) => new Promise(done => {
  const req = http.request({ host: '127.0.0.1', port, path: '/ask', method: 'POST', headers }, res => { res.resume(); done(res.statusCode) })
  req.on('error', () => done(0)); req.end('{"hook_event_name":"PermissionRequest"}')
})

/** A Meow with a config folder of its own, so that the runs can go side by side. */
async function meow(name, onAsk) {
  const events = [], asks = [], secret = newSecret(), config = path.join(root, name + '-config')
  const bridge = await new Bridge({ port: 0, secret, onEvent: e => events.push(e), onAsk: (e, answer) => { asks.push(e); onAsk(e, answer) } }).start()
  connect({ port: bridge.port, secret }, config)
  return { bridge, events, asks, secret, config }
}

async function main() {
  const modelPort = await listen(model), proxyPort = await listen(proxy)

  // The settings file: what was there stays, and comes back.
  const folder = path.join(root, 'settings'), file = path.join(folder, 'settings.json')
  fs.mkdirSync(folder)
  const mine = { theme: 'dark', permissions: { allow: ['Read'] }, hooks: { Stop: [{ hooks: [{ type: 'command', command: 'echo mine' }] }] } }
  fs.writeFileSync(file, '\uFEFF' + JSON.stringify(mine))
  connect({ port: 1, secret: 'a' }, folder); connect({ port: 1, secret: 'b' }, folder)
  const now = JSON.parse(fs.readFileSync(file, 'utf8'))
  check('settings: connecting twice adds Meow once and keeps what was there', now.theme === 'dark' && now.hooks.Stop.length === 2 && now.hooks.PermissionRequest.length === 1 && now.hooks.Stop[0].hooks[0].command === 'echo mine')
  disconnect(folder)
  check('settings: disconnecting leaves the file as it was', JSON.stringify(JSON.parse(fs.readFileSync(file, 'utf8'))) === JSON.stringify(mine))
  fs.writeFileSync(file, '{ broken')
  let threw = false
  try { connect({ secret: 'a' }, folder) } catch { threw = true }
  check('settings: a file it cannot read is left alone', threw && fs.readFileSync(file, 'utf8') === '{ broken')

  const [yes, no, slow, office, closed] = await Promise.all([
    meow('allow', (_, answer) => answer('allow')), meow('deny', (_, answer) => answer('deny')),
    meow('slow', async (_, answer) => { await wait(8000); answer('allow') }), meow('office', (_, answer) => answer('allow')), meow('closed', () => {})])
  await closed.bridge.stop()

  check('only Claude Code is let in: no secret, a web page, another name', (await Promise.all([
    post(yes.bridge.port, {}), post(yes.bridge.port, { 'X-Meow': yes.secret, Origin: 'https://example.com' }),
    post(yes.bridge.port, { 'X-Meow': yes.secret, Host: 'example.com' })])).every(status => status === 403) && !yes.asks.length)
  const address = Object.values(os.networkInterfaces()).flat().find(a => a.family === 'IPv4' && !a.internal)
  if (address) check('other computers cannot reach it', await new Promise(done => {
    const s = net.connect({ host: address.address, port: yes.bridge.port, timeout: 3000 })
    s.on('connect', () => { s.destroy(); done(false) }); s.on('error', () => done(true)); s.on('timeout', () => { s.destroy(); done(true) })
  }))

  const url = `http://127.0.0.1:${proxyPort}`, through = { HTTP_PROXY: url, HTTPS_PROXY: url, http_proxy: url, https_proxy: url }
  const first = await Promise.all([run('allow', modelPort, yes.config), run('deny', modelPort, no.config)])
  const second = await Promise.all([run('slow', modelPort, slow.config), run('office', modelPort, office.config, through), run('closed', modelPort, closed.config)])
  const [allow, deny, late, viaProxy, noMeow] = [...first, ...second]
  const say = r => `code ${r.code}, ran ${r.ran}, ${r.took} ms: ${r.out}`

  check('Claude Code asked, and Meow heard exactly what will run', yes.asks.length === 1 && yes.asks[0].tool_input.command === COMMAND, JSON.stringify(yes.asks).slice(0, 400) + say(allow))
  check('Allow on Meow: the command ran', allow.ran && allow.code === 0, say(allow))
  check('Deny on Meow: it did not run, and Claude went on', no.asks.length === 1 && !deny.ran && deny.code === 0, say(deny))
  check('an answer after 8 seconds still counts', late.ran && late.took > 8000, say(late))
  check('Meow closed: Claude Code is not stuck', !noMeow.ran && noMeow.code === 0 && noMeow.took < 30000, say(noMeow))
  const heard = [...new Set(yes.events.map(e => e.hook_event_name))]
  check('Meow heard the session start work, use a tool and finish', ['UserPromptSubmit', 'PreToolUse', 'PostToolUse', 'Stop'].every(e => heard.includes(e)), heard.join(' '))
  check('each event says which session and folder', yes.events.every(e => e.session_id && e.cwd))
  const leaked = seen.filter(u => u.includes(`:${office.bridge.port}`))
  console.log(`      (the proxy was shown ${seen.length} requests)`)
  check('behind an office proxy: nothing meant for Meow goes through it', leaked.length === 0, `${leaked.length} of ${seen.length} requests: ${leaked[0]}`)
  check('behind an office proxy: Meow still answers', viaProxy.ran, say(viaProxy))
  console.log(`\nHeard, in order: ${yes.events.map(e => e.hook_event_name).join(', ')}`)
  console.log(`${process.platform} ${os.release()}, Claude Code ${version}, using ${yes.asks[0] && yes.asks[0].tool_name}. ${failures ? failures + ' FAILED' : 'ALL PASSED'}`)
  for (const m of [yes, no, slow, office]) await m.bridge.stop()
}

main().catch(e => { console.error(e); failures++ }).finally(() => {
  try { fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 }) } catch {}
  process.exit(failures ? 1 : 0)
})
