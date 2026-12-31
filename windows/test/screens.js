'use strict'
// Clicks through the try-out and the real widget, out of sight, and takes pictures. With a path to Claude Code, the
// real one asks and the click on the card answers it.  electron test/screens.js <folder for pictures> [claude]
process.env.MEOW_TEST = '1'
const { app } = require('electron')
const fs = require('node:fs'), os = require('node:os'), path = require('node:path')
const { spawn } = require('node:child_process')
const { startWidget, startTryout } = require('../app/main')
const { connect } = require('../bridge')
const { pidOf } = require('../app/reach')
const { model, COMMAND } = require('./model')
const [shots = path.join(os.tmpdir(), 'meow pictures'), claude] = process.argv.slice(process.argv.findIndex(a => a.endsWith('screens.js')) + 1)
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'meow screens '))
app.setPath('userData', path.join(root, 'app'))
app.on('window-all-closed', () => {})
fs.mkdirSync(shots, { recursive: true })
let failures = 0, count = 0
const check = (name, ok, more = '') => { count++; if (!ok) failures++; console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}  ${ok ? '' : JSON.stringify(more)}`) }
const wait = ms => new Promise(done => setTimeout(done, ms))

function hands(win) {
  const js = code => win.webContents.executeJavaScript(code), errors = []
  win.webContents.on('console-message', e => { if (e.level === 'error' || e.level === 'warning') errors.push(e.message) })
  const at = async (find, dx = 0.5) => js(`(() => { const e = ${find.startsWith('=') ? `[...document.querySelectorAll('button')].filter(b => b.offsetParent && b.textContent.trim() === ${JSON.stringify(find.slice(1))}).at(-1)` : `document.querySelector(${JSON.stringify(find)})`}; if (!e) return null; const r = e.getBoundingClientRect(); return { x: Math.round(r.x + r.width * ${dx}), y: Math.round(r.y + r.height / 2) } })()`)
  const move = p => win.webContents.sendInputEvent({ type: 'mouseMove', ...p })
  const press = p => { win.webContents.sendInputEvent({ type: 'mouseDown', button: 'left', clickCount: 1, ...p }); win.webContents.sendInputEvent({ type: 'mouseUp', button: 'left', clickCount: 1, ...p }) }
  return { js, at, move, press, errors,
    async hover(find) { const p = await at(find); if (p) move(p); await wait(260); return !!p },
    async click(find, dx) { const p = await at(find, dx); if (!p) return false; move(p); await wait(30); press(p); await wait(150); return true },
    async away() { move({ x: 60, y: 640 }); await wait(600) },
    async shot(name) { win.webContents.invalidate(); await wait(300); // (a fresh picture, not the last one painted)
      fs.writeFileSync(path.join(shots, name + '.png'), (await win.webContents.capturePage()).toPNG()) },
    see: () => js(`({ open: panel.classList.contains('open'), panel: !panel.hidden, mini: !mini.hidden, card: card.hidden ? '' : card.innerText, count: document.querySelector('.count').textContent, toast: toast.hidden ? '' : toast.textContent,
      width: panel.offsetWidth, rows: [...document.querySelectorAll('.row')].map(r => r.dataset.mood + ':' + r.querySelector('.title').textContent), tops: [...document.querySelectorAll('.row')].map(r => r.getBoundingClientRect().top), more: document.querySelector('.more').innerText.trim() })`) }
}

async function tryout() {
  const win = await startTryout({ offscreen: true }), h = hands(win)
  await wait(300)
  let s = await h.see()
  check('at rest: a strip of four, pink first, and no card', !s.open && s.width === 62 && !s.card && s.rows.length === 4 && s.rows.every(r => /^(asks|error)/.test(r)), s)
  const tops = s.tops
  await h.shot('1-strip')
  await h.hover('.row'); s = await h.see()
  check('under the mouse the list opens, and no cat moves up or down', s.open && s.width === 372 && JSON.stringify(s.tops) === JSON.stringify(tops) && s.more.includes('Show 3 more'), s)
  await h.shot('2-list')
  await h.click('.more'); s = await h.see()
  check('show more', s.rows.length === 7 && s.more.includes('Show less'), s)
  await h.shot('3-list-all')
  await h.away(); s = await h.see()
  check('the mouse leaves: a strip of four again', !s.open && s.rows.length === 4, s)

  await h.hover('.row'); await h.js('window.early = document.querySelector(".row").click(), document.querySelector("#card .do.main").click()'); s = await h.see()
  check('a click opens the card, and a second one at once does not answer it', s.card.includes('Run the project\u2019s tests') && s.card.includes('npm test') && !s.open, s)
  await wait(500); await h.shot('4-card-allow')
  await h.click('=Open session'); s = await h.see()
  check('open session: says what is still to come', s.toast.includes('window forward') && !!s.card, s)
  await h.hover('.row'); s = await h.see()
  check('beside a card the strip stays a strip', !s.open && !!s.card, s)
  await h.click('=Allow once'); s = await h.see()
  check('allow: the card goes and the cat works', !s.card && s.rows.length === 4 && !s.rows.includes('asks:Website: login page'), s)
  const allowed = Date.now()

  await h.away(); await h.click('.row[aria-label^="Photo sorter"]'); await wait(500)
  check('a question: Next waits for a choice', await h.js('[...document.querySelectorAll(".do")].find(b => b.textContent === "Next").disabled'))
  await h.shot('5-card-question')
  await h.click('.choice'); await h.click('=Next'); s = await h.see()
  check('the second question', s.card.includes('What should I skip?') && s.card.includes('2 of 2'), s)
  await h.click('.choice'); await h.click('.choice:nth-child(3)'); await h.shot('6-card-question-2')
  await h.click('=Send'); s = await h.see()
  check('send', !s.card, s)

  await h.click('.row[aria-label^="Clean up"]'); await wait(500); s = await h.see()
  check('deleting: no Allow', s.card.includes('delete or overwrite') && !s.card.includes('Allow once') && s.card.includes('Deny'), s)
  await h.shot('7-card-risky')
  await h.click('#card .icon'); s = await h.see()
  check('closing a card answers nothing', !s.card && s.rows.includes('asks:Clean up old files'), s)

  await h.click('.row[aria-label^="Trip planner"]'); await wait(200); s = await h.see()
  check('a finished cat: its last message, and gray', s.card.includes('Day 2') && s.rows.includes('seen:Trip planner'), s)
  await h.shot('8-card-last')
  await h.click('=Close'); await h.away()
  await wait(Math.max(0, 6400 - (Date.now() - allowed))); s = await h.see()
  check('what was allowed finishes, pink, and opens nothing by itself', s.rows.includes('ready:Website: login page') && !s.card && !s.open, s)

  await h.hover('.row'); await h.click('[aria-label=Minimize]'); await h.away(); s = await h.see()
  check('minimized: a paw with the number waiting', s.mini && !s.panel && +s.count > 0, s)
  await h.shot('9-mini')
  await h.click('#ask'); await h.hover('#mini'); s = await h.see()
  check('minimized stays minimized when something new asks, and under the mouse', s.mini && !s.panel, s)
  await h.click('#mini'); s = await h.see()
  check('a click on the paw brings the list', s.open && !s.mini && s.rows[0] === 'asks:Garden website', s)
  await h.click('.head [aria-label="Hide Meow"]'); await h.js('document.getElementById("ask").click()'); await wait(100)
  s = await h.see()
  check('hidden: a note says how to get it back, and nothing new shows', !s.panel && !s.mini && !s.card && (await h.js('gone.innerText')).includes('Click the pink paw by the clock'), s)
  await h.shot('12-hidden')
  await h.click('#gone .do.main'); s = await h.see()
  check('OK: the note goes too', !s.panel && await h.js('gone.hidden'), s)
  await h.click('#tray'); s = await h.see()
  check('the paw by the clock brings it back', s.panel, s)
  await h.click('#tray')
  check('and then shows its menu', (await h.js('menu.innerText')).includes('Quit Meow'))
  await h.shot('13-menu')
  await h.click('=Disconnect from Claude Code\u2026'); await h.shot('14-disconnect')
  await h.click('=Disconnect'); await h.hover('#panel'); s = await h.see()
  check('disconnected: no cats, and a way back', !s.rows.length && (await h.js('panel.innerText')).includes('not connected'), s)
  await h.shot('15-not-connected')
  await h.click('.empty .do'); await h.shot('16-connect')
  await h.click('=Connect'); s = await h.see()
  check('connected again', s.rows.length === 4 && s.toast.startsWith('Connected'), s)
  await h.hover('.row'); const over = await h.js('toast.getBoundingClientRect().top >= panel.getBoundingClientRect().bottom')
  check('a message never lies over the list', over)
  await h.away()

  await h.hover('.row'); const grip = await h.at('.head', 0.2)
  h.move(grip); win.webContents.sendInputEvent({ type: 'mouseDown', button: 'left', clickCount: 1, ...grip })
  for (const y of [40, 80, 120]) { win.webContents.sendInputEvent({ type: 'mouseMove', x: grip.x, y: grip.y + y, button: 'left', modifiers: ['leftButtonDown'] }); await wait(30) }
  win.webContents.sendInputEvent({ type: 'mouseUp', button: 'left', clickCount: 1, x: grip.x, y: grip.y + 120 }); await wait(100)
  const to = await h.at('.head', 0.2)
  check('it can be dragged', to.y - grip.y === 120, { grip, to })
  check('no errors in the try-out', !h.errors.length, h.errors)
  win.destroy()
}

async function real() {
  const folder = path.join(root, 'app'), conf = path.join(root, 'conf'), asked = [], links = []
  let say = { button: 1 }, quits = 0
  const meow = await startWidget(folder, conf, { port: 0, offscreen: true, scripted: true, ask: async q => { asked.push(q.title); return say }, quit: () => quits++, link: async url => links.push(url) })
  const { win, store, bridge } = meow, h = hands(win), settings = path.join(conf, 'settings.json')
  const pick = async label => { const row = meow.items().find(r => r.label?.startsWith(label)); row?.click(); await wait(300); return !!row }
  await wait(200); await h.hover('#panel')
  check('not connected: it says so, and has not touched the settings', (await h.js('panel.innerText')).includes('not connected') && !fs.existsSync(settings))
  await h.click('.empty .do'); await wait(200)
  check('it asks before connecting, and "Not now" changes nothing', asked[0] === 'Connect Meow to Claude Code?' && !fs.existsSync(settings) && !meow.isConnected())
  say = { button: 0 }
  fs.mkdirSync(conf); fs.writeFileSync(settings, '{ broken')
  await pick('Connect to')
  check('settings it cannot read: it says so and leaves them', asked.at(-1) === 'Meow changed nothing' && fs.readFileSync(settings, 'utf8') === '{ broken' && !meow.isConnected(), asked)
  fs.writeFileSync(settings, '{"model":"x"}')
  await pick('Connect to')
  check('connected from the paw\u2019s menu', meow.isConnected() && fs.readFileSync(settings, 'utf8').includes('X-Meow') && (await h.see()).toast.startsWith('Connected'))
  await pick('Hide Meow')
  check('hidden from the menu', meow.isHidden() && !(await h.see()).panel)
  await pick('Show Meow')
  check('and shown', !meow.isHidden() && (await h.see()).panel)
  store.hear({ session_id: 'cli-1', hook_event_name: 'UserPromptSubmit', cwd: '/x', prompt: 'App session' }, 'claude-desktop')
  store.hear({ session_id: 'cli-1', hook_event_name: 'Stop', last_assistant_message: 'Done.' })
  await wait(100); await h.away(); await h.click('.row'); await wait(500); await h.click('=Open session'); await wait(100)
  check('a session that is not found: it says so', !links.length && (await h.see()).toast.includes('find this session'), await h.see())
  process.env.APPDATA = path.join(root, 'Roaming')
  const place = path.join(root, 'Roaming', 'Claude', 'claude-code-sessions', 'a', 'o'); fs.mkdirSync(place, { recursive: true })
  fs.writeFileSync(path.join(place, 'local_1.json'), JSON.stringify({ sessionId: 'local_1', cliSessionId: 'cli-1' }))
  await h.click('=Open session'); await wait(100)
  check('a session of the Claude app opens by its link', links[0] === 'claude://code/continue?session=local_1' && !(await h.see()).card, links)
  fs.mkdirSync(path.join(conf, 'sessions')); fs.writeFileSync(path.join(conf, 'sessions', '5.json'), JSON.stringify({ sessionId: 'cli-1', pid: 5, hostSessionId: 'local_open' }))
  await h.click('.row'); await wait(500); await h.click('=Open session'); await wait(100)
  check('an open one, by what Claude Code itself notes', links[1] === 'claude://code/continue?session=local_open', links)
  await pick('Disconnect')
  check('disconnected: the settings are as they were, and the list is empty', !meow.isConnected() && JSON.stringify(JSON.parse(fs.readFileSync(settings))) === '{"model":"x"}' && !(await h.see()).rows.length)
  await pick('Quit'); check('quit', quits === 1)
  await pick('Connect to')
  await h.away(); await h.hover('#panel')
  check('no sessions yet: it says so', (await h.js('panel.innerText')).includes('No Claude Code sessions yet'))
  await h.shot('10-empty')
  store.hear({ session_id: 'x', hook_event_name: 'UserPromptSubmit', cwd: '/x', prompt: '<img src=x onerror="window.bad=1"><b>hi</b>' })
  await wait(200)
  check('words from a session are only ever words', !(await h.js('window.bad || !!document.querySelector(".title b, .title img")')))
  check('the window cannot reach the computer', await h.js('typeof require === "undefined" && typeof process === "undefined" && Object.keys(meow).join() === "keeps,act,onState,onSay,onWent,onHidden"'))
  store.hear({ session_id: 'x', hook_event_name: 'SessionEnd' })
  if (claude) for (const [button, runs] of [['Allow once', true], ['Deny', false]]) {
    const config = path.join(root, button), cwd = path.join(root, 'work ' + button)
    fs.mkdirSync(cwd)
    connect({ port: bridge.port, secret: JSON.parse(fs.readFileSync(path.join(folder, 'connection.json'))).secret }, config)
    const server = model(runs ? 'mkdir made' : COMMAND); await new Promise(done => server.listen(0, '127.0.0.1', done))
    const env = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^(CLAUDE|ANTHROPIC|GITHUB|GH_|ACTIONS|MEOW|ELECTRON)|_proxy$/i.test(k)))
    Object.assign(env, { CLAUDE_CONFIG_DIR: config, ANTHROPIC_BASE_URL: `http://127.0.0.1:${server.address().port}`, ANTHROPIC_API_KEY: 'not-a-key', CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC: '1', DISABLE_AUTOUPDATER: '1' })
    const child = spawn(claude, ['-p', `Please try ${button}.`, '--permission-mode', 'default'], { cwd, env, stdio: ['ignore', 'pipe', 'pipe'] })
    let out = '', code = null; child.stdout.on('data', d => { out += d }); child.stderr.on('data', d => { out += d }); child.on('close', c => { code = c })
    for (let i = 0; i < 150 && !store.asks.length && code === null; i++) await wait(200)
    await wait(200); let s = await h.see()
    check(`real Claude Code asks: a pink cat, and no card by itself (${button})`, s.rows.length === 1 && s.rows[0].startsWith('asks:Please try') && !s.card, { s, out })
    await h.click('.row'); await wait(550); s = await h.see()
    check(`its card shows exactly what will run (${button})`, s.card.includes(runs ? 'mkdir made' : COMMAND), s)
    if (runs) { await h.shot('11-real'); check('Claude Code says which program a session is', pidOf(store.asks[0].session, config) === child.pid, { pid: child.pid, files: fs.readdirSync(config) }) }
    check(`the click on ${button}`, await h.click('=' + button))
    for (let i = 0; i < 100 && code === null; i++) await wait(200)
    check(runs ? 'the command ran' : 'it did not run, and Claude went on', code === 0 && (runs ? fs.existsSync(path.join(cwd, 'made')) : !fs.existsSync(path.join(cwd, 'ran.txt'))), { code, out })
    await h.away(); child.kill(); server.close()
  }
  check('no errors in the widget', !h.errors.length, h.errors)
  await meow.stop()
}

app.whenReady().then(() => Promise.all([tryout(), real()])).catch(e => { console.error(e); failures++ }).finally(() => {
  try { fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 }) } catch {}
  console.log(`${count - failures} of ${count} screen checks passed`)
  app.exit(failures ? 1 : 0)
})
