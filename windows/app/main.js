'use strict'
// The app: a clear window along the right edge of the screen, the paw by the clock, and the connection to Claude Code.
//   electron .         the widget        electron . --try   the try-out: a pretend desktop with made-up sessions
//   Meow.exe --disconnect   takes Meow out of Claude Code's settings and quits (the uninstaller's)
const { app, BrowserWindow, Menu, Tray, dialog, ipcMain, screen, shell } = require('electron')
const fs = require('node:fs')
const path = require('node:path')
const bridgeWork = require('../bridge')
const { Bridge, newSecret, configFolder, PORT } = bridgeWork
const { Store } = require('./store')
const { reach } = require('./reach')
const Words = require('./words')

const WIDTH = 560, PORTS = 10
const page = name => path.join(__dirname, name)
const web = extra => ({ contextIsolation: true, nodeIntegration: false, sandbox: true, ...extra })

/** This computer's own secret for the connection, made once. */
function secretIn(folder) {
  const file = path.join(folder, 'connection.json')
  try { const { secret } = JSON.parse(fs.readFileSync(file, 'utf8')); if (/^[0-9a-f]{48}$/.test(secret)) return secret } catch {}
  const secret = newSecret()
  fs.mkdirSync(folder, { recursive: true })
  fs.writeFileSync(file, JSON.stringify({ secret }), { mode: 0o600 })
  return secret
}

/** Asks in a window of Windows' own. Gives the button's number and the box that was ticked. */
async function askUser({ title, text, buttons, check }) {
  const { response, checkboxChecked } = await dialog.showMessageBox({ type: 'none', icon: page('paw.png'), title: 'Meow', message: title, detail: text, buttons, defaultId: 0,
    cancelId: buttons.length - 1, noLink: true, ...(check ? { checkboxLabel: check, checkboxChecked: false } : {}) })
  return { button: response, ticked: checkboxChecked }
}

const AT_LOGIN = { args: ['--at-login'] }
const startsAtLogin = () => process.platform === 'win32' && app.getLoginItemSettings(AT_LOGIN).openAtLogin
const startAtLogin = on => { if (process.platform === 'win32') app.setLoginItemSettings({ ...AT_LOGIN, openAtLogin: on }) }

/** folder: Meow's own files. claude: Claude Code's. `test`: { port, offscreen, scripted, ask, quit, link } */
async function startWidget(folder, claude, test = {}) {
  const ask = test.ask || askUser, quit = test.quit || (() => app.quit())
  const spot = () => { const a = screen.getPrimaryDisplay().workArea; return { x: a.x + a.width - WIDTH, y: a.y, width: WIDTH, height: a.height } }
  const win = new BrowserWindow({
    ...spot(), show: false,
    frame: false, transparent: true, resizable: false, movable: false, minimizable: false, maximizable: false, fullscreenable: false,
    hasShadow: false, skipTaskbar: true, focusable: false, alwaysOnTop: true, title: 'Meow',
    webPreferences: web({ preload: page('preload.js'), offscreen: !!test.offscreen })
  })
  const tell = (what, value) => { if (!win.isDestroyed()) win.webContents.send(what, value) }
  const secret = secretIn(folder)
  let hidden = false, connected = false, tray = null, due = null

  const store = new Store({ scripted: !!test.scripted, onChange: () => { due ??= setTimeout(() => { due = null; changed() }, 30) } })
  const hears = { secret,
    onEvent: (event, from) => store.hear(event, from),
    onAsk: (event, answer, from) => { if (!store.take(event, answer, from)) answer(null) },
    onGone: event => store.gone(event) }
  const bridge = await listen(test.port ?? PORT, hears)

  // MARK: Connecting. Only after the user says yes; later only Meow's own lines change.

  const options = { port: bridge.port, secret }
  const look = () => { try { return bridgeWork.standing(options, claude) } catch { return 'none' } }
  if (look() === 'old') try { bridgeWork.connect(options, claude) } catch {} // (it listens elsewhere now)
  connected = look() === 'connected'

  const failed = () => ask({ ...Words.unreadable, text: Words.unreadable.text + path.join(claude, 'settings.json') })
  let asking = false // (one question at a time)
  async function once(work) { if (asking) return; asking = true; try { await work() } finally { asking = false; changed() } }
  const connect = () => once(async () => {
    const { button, ticked } = await ask({ ...Words.connect, ...(startsAtLogin() ? { check: '' } : {}) })
    if (button !== 0) return
    try { bridgeWork.connect(options, claude) } catch { return void await failed() }
    connected = true
    if (ticked) startAtLogin(true)
    show(); tell('say', Words.connected)
  })
  const disconnect = () => once(async () => {
    if ((await ask(Words.disconnect)).button !== 0) return
    try { bridgeWork.disconnect(claude) } catch { return void await failed() }
    connected = false
    store.clear()
    show(); tell('say', Words.disconnected)
  })

  // MARK: The paw by the clock

  function show() { hidden = false; tell('hidden', false); changed() }
  function hide() { hidden = true; store.letGo(); tell('hidden', true); changed() }
  const now = () => ({ waiting: store.state().waiting, hidden, connected, atStart: startsAtLogin(), version: app.getVersion() })
  const choose = { show, hide, connect, disconnect, quit, atStart: () => { startAtLogin(!startsAtLogin()); changed() } }
  const items = () => Words.menu(now()).map(row => row
    ? { label: row.label, enabled: !row.off, click: choose[row.id], ...(row.checked === undefined ? {} : { type: 'checkbox', checked: row.checked }) }
    : { type: 'separator' })
  const menu = () => tray.popUpContextMenu(Menu.buildFromTemplate(items()))
  function changed() {
    const state = store.state()
    tell('state', { ...state, connected })
    if (tray && !tray.isDestroyed()) tray.setToolTip(!connected ? 'Meow: not connected' : state.waiting ? `Meow: ${state.waiting} waiting for you` : 'Meow')
  }

  // MARK: What the user clicks in the window

  const act = async (e, what, value) => {
    if (e.sender !== win.webContents) return
    switch (what) {
      case 'ready': return changed()
      case 'mouse': if (!test.offscreen) win.setIgnoreMouseEvents(value !== true, { forward: true }); return
      case 'look': return store.look(value)
      case 'close': return store.letGo()
      case 'answer': return void (value && store.answer(value.ask, value.what, value.answers))
      case 'connect': return connect()
      case 'hide': return hide()
      case 'show': return show()
      case 'open': {
        const s = store.sessions.get(value)
        if (!s) return
        if (await reach(s, { folder: claude, link: test.link || (url => shell.openExternal(url)) })) { store.visit(s.id); tell('went') }
        else tell('say', Words.lost)
      }
    }
  }
  ipcMain.on('act', act)
  const move = () => { if (!win.isDestroyed()) win.setBounds(spot()) }
  for (const event of ['display-metrics-changed', 'display-added', 'display-removed']) screen.on(event, move)
  win.on('closed', () => { ipcMain.off('act', act); for (const event of ['display-metrics-changed', 'display-added', 'display-removed']) screen.off(event, move) })
  lock(win)
  win.setAlwaysOnTop(true, 'screen-saver')
  if (!test.offscreen) win.setIgnoreMouseEvents(true, { forward: true })
  await win.loadFile(page('widget.html'))
  if (!test.offscreen) {
    win.showInactive()
    tray = new Tray(page(process.platform === 'win32' ? 'paw.ico' : 'paw.png'))
    tray.on('click', () => hidden ? show() : menu())
    tray.on('right-click', menu)
    changed()
  }
  return { win, store, bridge, items, show, connect, disconnect, isHidden: () => hidden, isConnected: () => connected,
    async stop() { tray?.destroy(); await bridge.stop(); if (!win.isDestroyed()) win.destroy() } }
}

/** The usual port, or the next free one. */
async function listen(port, hears) {
  for (let i = 0; ; i++) {
    try { return await new Bridge({ ...hears, port: port ? port + i : 0 }).start() } catch (error) {
      if (!['EADDRINUSE', 'EACCES'].includes(error.code) || i + 1 >= PORTS) throw error
    }
  }
}

/** The window shows Meow's own page and nothing else, ever. */
function lock(win) {
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }))
  win.webContents.on('will-navigate', e => e.preventDefault())
  win.webContents.session.setPermissionRequestHandler((_, __, answer) => answer(false))
}

async function startTryout(test = {}) {
  const win = new BrowserWindow({ width: 1200, height: 778, useContentSize: true, show: !test.offscreen, title: 'Meow for Windows: try-out', backgroundColor: '#5C8FC7', webPreferences: web({ offscreen: !!test.offscreen }) })
  lock(win)
  await win.loadFile(page('tryout.html'))
  return win
}

module.exports = { startWidget, startTryout }

async function run() {
  const claude = configFolder()
  if (process.argv.includes('--disconnect')) {
    try { if (fs.existsSync(path.join(claude, 'settings.json'))) bridgeWork.disconnect(claude) } finally { startAtLogin(false); app.quit() }
    return
  }
  // (On a Mac this is only for looking, and never touches the settings of the Claude Code in use.)
  if (process.platform !== 'win32' && !process.env.CLAUDE_CONFIG_DIR) throw new Error('On a Mac, set CLAUDE_CONFIG_DIR to a folder of its own first.')
  if (!app.requestSingleInstanceLock()) return app.quit()
  let meow
  try { meow = await startWidget(app.getPath('userData'), claude) } catch (error) {
    console.error(error)
    if (['EADDRINUSE', 'EACCES'].includes(error.code)) await askUser(Words.busy)
    return app.exit(1)
  }
  app.on('second-instance', () => meow.show()) // (opened again: that is how a hidden Meow comes back, too)
  let stopped = false
  app.on('before-quit', e => { if (stopped) return; e.preventDefault(); meow.stop().finally(() => { stopped = true; app.quit() }) })
  if (!meow.isConnected() && !process.argv.includes('--at-login')) await meow.connect()
}

if (!process.env.MEOW_TEST) {
  const trying = process.argv.includes('--try')
  app.setAppUserModelId('com.meow.widget')
  app.whenReady().then(trying ? () => startTryout() : run).catch(error => { console.error(error); app.exit(1) })
  app.on('window-all-closed', () => { if (trying) app.quit() })
}
