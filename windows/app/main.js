'use strict'
// The app: a clear window along the right edge of the screen, and the connection to Claude Code.
//   electron .         the widget        electron . --try   the try-out: a pretend desktop with made-up sessions
const { app, BrowserWindow, ipcMain, screen } = require('electron')
const fs = require('node:fs')
const path = require('node:path')
const { Bridge, newSecret, PORT } = require('../bridge')
const { Store } = require('./store')

const WIDTH = 560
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

/** `test`: { port, offscreen, scripted } */
async function startWidget(folder, test = {}) {
  const area = screen.getPrimaryDisplay().workArea
  const win = new BrowserWindow({
    x: area.x + area.width - WIDTH, y: area.y, width: WIDTH, height: area.height, show: false,
    frame: false, transparent: true, resizable: false, movable: false, minimizable: false, maximizable: false, fullscreenable: false,
    hasShadow: false, skipTaskbar: true, focusable: false, alwaysOnTop: true, title: 'Meow',
    webPreferences: web({ preload: page('preload.js'), offscreen: !!test.offscreen })
  })
  const tell = (what, value) => { if (!win.isDestroyed()) win.webContents.send(what, value) }
  let due = null
  const store = new Store({ scripted: !!test.scripted, onChange: () => { due ??= setTimeout(() => { due = null; tell('state', store.state()) }, 30) } })
  const bridge = new Bridge({
    port: test.port ?? PORT, secret: secretIn(folder),
    onEvent: (event, from) => store.hear(event, from),
    onAsk: (event, answer, from) => { if (!store.take(event, answer, from)) answer(null) },
    onGone: event => store.gone(event)
  })

  const act = (e, what, value) => {
    if (e.sender !== win.webContents) return
    switch (what) {
      case 'ready': return tell('state', store.state())
      case 'mouse': if (!test.offscreen) win.setIgnoreMouseEvents(value !== true, { forward: true }); return
      case 'look': return store.look(value)
      case 'close': return store.letGo()
      case 'answer': return void (value && store.answer(value.ask, value.what, value.answers))
      case 'open': return tell('say', 'Opening the session from here comes in the next step.')
    }
  }
  ipcMain.on('act', act)
  win.on('closed', () => ipcMain.off('act', act))
  lock(win)
  win.setAlwaysOnTop(true, 'screen-saver')
  if (!test.offscreen) win.setIgnoreMouseEvents(true, { forward: true })
  await win.loadFile(page('widget.html'))
  if (!test.offscreen) win.showInactive()
  await bridge.start()
  return { win, store, bridge }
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

if (!process.env.MEOW_TEST) {
  const trying = process.argv.includes('--try')
  if (!trying && !app.requestSingleInstanceLock()) app.quit()
  else app.whenReady().then(() => trying ? startTryout() : startWidget(app.getPath('userData')))
    .catch(error => { console.error(error); app.exit(1) })
  app.on('window-all-closed', () => app.quit())
}
