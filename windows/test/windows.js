'use strict'
// The whole app on a real Windows computer, as a person would use it: install, connect, answer from a card with the
// mouse, open a session's window, hide, quit, uninstall.   node test/windows.js <Meow-Setup.exe> <folder for pictures>
const fs = require('node:fs'), http = require('node:http'), os = require('node:os'), path = require('node:path')
const { execFileSync, spawn } = require('node:child_process')
const koffi = require('koffi')
const [setup, shots] = process.argv.slice(2).map(p => path.resolve(p))
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'meow app ')), conf = path.join(root, 'claude'), settings = path.join(conf, 'settings.json')
const exe = path.join(process.env.LOCALAPPDATA, 'Programs', 'Meow', 'Meow.exe'), env = { ...process.env, CLAUDE_CONFIG_DIR: conf }
const before = '{"model":"x"}'
fs.mkdirSync(path.join(conf, 'sessions'), { recursive: true }); fs.mkdirSync(shots, { recursive: true }); fs.writeFileSync(settings, before)

const user = koffi.load('user32.dll')
const mouse = user.func('void __stdcall mouse_event(uint32 f, uint32 x, uint32 y, uint32 d, uintptr_t e)'), metric = user.func('int __stdcall GetSystemMetrics(int i)')
// (Moves as a mouse does. SetCursorPos only puts the pointer somewhere, and programs that listen for the mouse are not told.)
const place = (x, y) => mouse(0x8001, Math.ceil(x * 65536 / metric(0)), Math.ceil(y * 65536 / metric(1)), 0, 0)
const key = user.func('void __stdcall keybd_event(uint8 k, uint8 s, uint32 f, uintptr_t e)'), frontWindow = user.func('intptr_t __stdcall GetForegroundWindow()')
const titleOf = user.func('int __stdcall GetWindowTextW(intptr_t h, _Out_ uint8 *t, int n)'), bring = user.func('bool __stdcall SetForegroundWindow(intptr_t h)')
const find = user.func('intptr_t __stdcall FindWindowW(str16 c, str16 t)')

let failures = 0, pictures = 0
const check = (name, ok, more = '') => { if (!ok) failures++; console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}  ${ok ? '' : JSON.stringify(more)}`) }
const wait = ms => new Promise(done => setTimeout(done, ms))
const until = async (test, ms = 15000) => { for (const end = Date.now() + ms; Date.now() < end; await wait(200)) if (test()) return true; return false }
const front = () => { const b = Buffer.alloc(1024), n = titleOf(frontWindow(), b, 512); return b.toString('utf16le', 0, n * 2) }
const press = async k => { key(k, 0, 0, 0); key(k, 0, 2, 0); await wait(300) }
async function click(x, y) { place(x - 3, y); await wait(150); place(x, y); await wait(350); mouse(2, 0, 0, 0, 0); await wait(40); mouse(4, 0, 0, 0, 0); await wait(900) }
function snap(name, ...box) {
  const out = execFileSync('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'snap.ps1'), path.join(shots, `${++pictures}-${name}.png`), ...box.map(String)], { encoding: 'utf8' })
  const at = /button (\d+) (\d+)/.exec(out), area = /area (\S+) (\S+) (\S+) (\S+)/.exec(out)
  return { dark: /dark/.test(out), strip: /strip/.test(out), button: at && [+at[1], +at[2]], right: +area[3], bottom: +area[4], top: +area[2] }
}
const lines = () => { const hooks = JSON.parse(fs.readFileSync(settings, 'utf8')).hooks || {}; return Object.values(hooks).flat().flatMap(g => g.hooks) }
const post = (where, event) => {
  const hook = lines().find(h => h.url.endsWith('/' + where)), body = JSON.stringify({ cwd: 'C:\\x', ...event })
  return new Promise((done, failed) => {
    const req = http.request(hook.url, { method: 'POST', headers: { 'X-Meow': hook.headers['X-Meow'], 'X-Entrypoint': 'cli', 'Content-Length': Buffer.byteLength(body) } }, res => { let t = ''; res.on('data', d => { t += d }); res.on('end', () => done(t)) })
    req.on('error', failed); req.end(body)
  })
}
const running = () => /Meow\.exe/i.test(execFileSync('tasklist', ['/FI', 'IMAGENAME eq Meow.exe'], { encoding: 'utf8' }))

;(async () => {
  execFileSync(setup, ['/S'], { timeout: 120000 })
  check('it installs without an administrator', await until(() => fs.existsSync(exe)))
  execFileSync('powershell', ['-NoProfile', '-Command', 'Get-Process Meow -ErrorAction SilentlyContinue | Stop-Process -Force; exit 0']) // (in case the installer opened it, without this test's own settings)
  await wait(1500)

  spawn(exe, [], { env, detached: true, stdio: 'ignore' }).unref()
  check('it starts and asks before connecting', await until(() => find(null, 'Meow') && running()) && fs.readFileSync(settings, 'utf8') === before)
  await wait(2500); snap('connect')
  const dialog = find('#32770', 'Meow'); if (dialog) bring(dialog); await wait(300)
  await press(0x0D)
  check('yes connects it', await until(() => lines().length === 9), fs.readFileSync(settings, 'utf8'))
  await wait(5000)

  // Two sessions, in a classic console window and in the terminal Windows itself picks, with another window in front.
  const script = path.join(root, 'session.js'), started = []
  fs.writeFileSync(script, 'const name = process.argv[2]; process.title = name + " session"; setInterval(() => {}, 1000); require("fs").writeFileSync(require("path").join(__dirname, name), String(process.pid))')
  const launch = (program, ...args) => execFileSync('powershell', ['-NoProfile', '-Command', `Start-Process '${program}'${args.length ? ` -ArgumentList '${args.map(a => `"${a}"`).join(' ')}'` : ''}`], { stdio: 'ignore' })
  for (const [id, name, ...how] of [['s', 'Classic', 'conhost.exe', process.execPath], ['t', 'Terminal', process.execPath]]) {
    launch(...how, script, name)
    const opened = await until(() => fs.existsSync(path.join(root, name)))
    check(`(a stand-in session opened: ${name})`, opened)
    if (!opened) continue
    await wait(500)
    const pid = +fs.readFileSync(path.join(root, name), 'utf8'); started.push(pid)
    fs.writeFileSync(path.join(conf, 'sessions', pid + '.json'), JSON.stringify({ sessionId: id, pid }))
  }
  launch('notepad.exe'); await wait(3000)

  await post('event', { session_id: 's', hook_event_name: 'UserPromptSubmit', prompt: 'Website: login page' })
  const event = { session_id: 's', hook_event_name: 'PermissionRequest', tool_name: 'PowerShell', tool_input: { command: 'npm test', description: 'Run the tests' } }
  let answer = null; const asked = post('ask', event).then(t => { answer = t })
  await wait(1500); const at = snap('cat')
  const x = at.right - 43, y = at.top + 234
  place(x, y); await wait(1000); const wide = snap('list')
  check('under the mouse the list opens', wide.dark)
  place(200, 200); await wait(1000)
  await click(x, y)
  const was = front(), card = snap('card', at.right - 526, at.top + 200, at.right - 86, at.bottom)
  check('a click on the cat opens its card, and takes nothing from the window in use', !!card.button && answer === null && !/^Meow$/.test(was), { card, was })
  if (card.button) await click(...card.button)
  check('a click on Allow once answers', await until(() => answer !== null, 4000) && /"behavior":"allow"/.test(answer), answer)

  for (const [id, name] of [['s', 'Classic'], ['t', 'Terminal']]) {
    if (id !== 's') await post('event', { session_id: id, hook_event_name: 'UserPromptSubmit', prompt: name })
    await post('event', { session_id: id, hook_event_name: 'Stop', last_assistant_message: 'The tests pass.' }); await wait(800)
    place(200, 660); await wait(600)
    bring(find('Notepad', null)); await wait(500)
    const before = front()
    await click(x, y)
    const last = snap('last-' + name, at.right - 526, at.top + 200, at.right - 86, at.bottom)
    if (last.button) await click(...last.button)
    check(`Open session brings its window forward: ${name}`, !before.startsWith(name) && await until(() => front().startsWith(name), 4000), { before, front: front(), last })
    snap('opened-' + name)
  }

  // Beside Meow's own pieces the mouse reaches what lies under its clear window.
  place(at.right - 300, at.bottom - 60); await wait(300)
  const under = user.func('intptr_t __stdcall WindowFromPoint(int64 p)'), px = BigInt(at.right - 300) | (BigInt(at.bottom - 60) << 32n)
  check('clicks beside it go through', under(px) !== find(null, 'Meow'))

  spawn(exe, [], { env, detached: true, stdio: 'ignore' }).unref(); await wait(2500)
  check('opened twice, it is still one Meow', running() && lines().length === 9)

  // The paw by the clock and its menu.
  const spot = (name, quiet) => { const out = execFileSync('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'spot.ps1'), name], { encoding: 'utf8' }), m = /at (\d+) (\d+)/.exec(out); if (!m && !quiet) console.log(`note: "${name}" ${out.trim().slice(0, 900)}`); return m && [+m[1], +m[2]] }
  const paw = async () => { let p = spot('Meow', true); if (!p) { const arrow = spot('Show Hidden Icons', true); if (arrow) await click(...arrow); p = spot('Meow') } if (p) await click(...p); return !!p }
  const choose = async name => { const p = spot(name); if (p) await click(...p); return !!p }
  const atStart = () => { try { return execFileSync('reg', ['query', 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run'], { encoding: 'utf8' }).split(/\r?\n/).find(l => /Meow\.exe/i.test(l)) || '' } catch { return '' } }
  const cats = () => snap('cats', 0, 0, 0, 0).strip
  check('the paw is by the clock', await paw()); snap('menu')
  const on = await choose('Start with Windows') && await until(() => atStart().includes('--at-login'), 4000)
  check('Start with Windows, from its menu', on, atStart())
  await paw(); await choose('Start with Windows')
  check('and off again', on && await until(() => !atStart(), 4000), atStart())
  await paw()
  const gone = await choose('Hide Meow') && !cats()
  check('Hide Meow', gone); await wait(300)
  await paw(); await wait(500)
  check('a click on the paw brings it back', gone && cats())
  await paw()
  check('Quit Meow', await choose('Quit Meow') && await until(() => !running(), 8000)); snap('quit')
  if (running()) execFileSync('powershell', ['-NoProfile', '-Command', 'Get-Process Meow | Stop-Process -Force'])
  await wait(1000)
  check('closed, nothing listens', await post('event', { session_id: 's', hook_event_name: 'Stop' }).then(() => false, () => true))

  execFileSync(path.join(path.dirname(exe), 'Uninstall Meow.exe'), ['/S'], { env, timeout: 60000 })
  check('uninstalled: the app is gone', await until(() => !fs.existsSync(exe), 40000))
  check('and so are its lines in Claude Code\u2019s settings', JSON.stringify(JSON.parse(fs.readFileSync(settings, 'utf8'))) === before, fs.readFileSync(settings, 'utf8'))
  for (const pid of started) try { process.kill(pid) } catch {}
  await Promise.race([asked.catch(() => {}), wait(100)])
  console.log(failures ? `${failures} FAILED` : 'ALL PASSED')
  process.exit(failures ? 1 : 0)
})().catch(error => { try { snap('error') } catch {} ; console.error(error); process.exit(1) })
