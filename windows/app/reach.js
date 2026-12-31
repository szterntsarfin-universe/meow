'use strict'
// "Open session": brings the window of a session forward. The Claude app has a link to each of its own sessions. For a
// terminal or an editor, Claude Code keeps a small file with the program each session runs as, and Windows tells which
// window that program lives in. It only asks for windows and brings one forward: it reads and types nothing in them.
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')

const list = folder => { try { return fs.readdirSync(folder, { withFileTypes: true }) } catch { return [] } }
const json = file => { try { return JSON.parse(fs.readFileSync(file, 'utf8')) } catch { return null } }

/** Claude Code's own note of an open session, <config folder>/sessions/<pid>.json: its program, and its name in the Claude app. */
function recordOf(session, folder) {
  for (const f of list(path.join(folder, 'sessions'))) {
    if (!f.name.endsWith('.json')) continue
    const record = json(path.join(folder, 'sessions', f.name))
    if (record?.sessionId === session && Number.isInteger(record.pid)) return record
  }
  return null
}
const pidOf = (session, folder) => recordOf(session, folder)?.pid || 0

const APP_ID = /^local_[A-Za-z0-9-]{1,64}$/
const linkTo = id => `claude://code/continue?session=${id}`

/** The Claude app's data folder. (Installed as a Windows package, its files are in the package's own folder.) */
function appFolders(env = process.env) {
  const roaming = env.APPDATA || path.join(os.homedir(), 'AppData', 'Roaming'), local = env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local')
  const packages = list(path.join(local, 'Packages')).filter(f => /claude/i.test(f.name)).map(f => path.join(local, 'Packages', f.name, 'LocalCache', 'Roaming', 'Claude'))
  return [path.join(roaming, 'Claude'), ...packages]
}

/** The same from the Claude app's records, which name both ids. (For a session that is not open any more.) */
function linkOf(session, folders = appFolders()) {
  for (const folder of folders) {
    const base = path.join(folder, 'claude-code-sessions')
    for (const account of list(base)) for (const org of list(path.join(base, account.name))) {
      const place = path.join(base, account.name, org.name)
      for (const f of list(place)) {
        if (!/^local_.*\.json$/.test(f.name)) continue
        const record = json(path.join(place, f.name))
        if (record?.cliSessionId === session && APP_ID.test(record.sessionId)) return linkTo(record.sessionId)
      }
    }
  }
  return ''
}

let calls = null
function windows() {
  if (calls) return calls
  const koffi = require('koffi')
  const user = koffi.load('user32.dll'), kernel = koffi.load('kernel32.dll')
  const Entry = koffi.struct('PROCESSENTRY32W', { dwSize: 'uint32', cntUsage: 'uint32', pid: 'uint32', heap: 'uintptr_t', module: 'uint32',
    threads: 'uint32', parent: 'uint32', pri: 'int32', flags: 'uint32', exe: koffi.array('char16', 260, 'String') })
  const Each = koffi.proto('bool __stdcall MeowEachWindow(intptr_t h, intptr_t l)')
  return calls = {
    size: koffi.sizeof(Entry),
    snapshot: kernel.func('intptr_t __stdcall CreateToolhelp32Snapshot(uint32 flags, uint32 pid)'),
    first: kernel.func('bool __stdcall Process32FirstW(intptr_t s, _Inout_ PROCESSENTRY32W *e)'),
    next: kernel.func('bool __stdcall Process32NextW(intptr_t s, _Inout_ PROCESSENTRY32W *e)'),
    close: kernel.func('bool __stdcall CloseHandle(intptr_t h)'),
    attach: kernel.func('bool __stdcall AttachConsole(uint32 pid)'),
    free: kernel.func('bool __stdcall FreeConsole()'),
    console: kernel.func('intptr_t __stdcall GetConsoleWindow()'),
    ancestor: user.func('intptr_t __stdcall GetAncestor(intptr_t h, uint32 flags)'),
    visible: user.func('bool __stdcall IsWindowVisible(intptr_t h)'),
    minimized: user.func('bool __stdcall IsIconic(intptr_t h)'),
    show: user.func('bool __stdcall ShowWindow(intptr_t h, int how)'),
    front: user.func('bool __stdcall SetForegroundWindow(intptr_t h)'),
    owner: user.func('uint32 __stdcall GetWindowThreadProcessId(intptr_t h, _Out_ uint32 *pid)'),
    title: user.func('int __stdcall GetWindowTextW(intptr_t h, _Out_ uint8 *text, int size)'),
    each: user.func('bool __stdcall EnumWindows(MeowEachWindow *each, intptr_t l)')
  }
}

/** Every program: pid → { parent, exe }. */
function programs(w) {
  const found = new Map(), s = w.snapshot(2, 0), entry = { dwSize: w.size, cntUsage: 0, pid: 0, heap: 0, module: 0, threads: 0, parent: 0, pri: 0, flags: 0, exe: '' }
  if (s === -1) return found
  for (let ok = w.first(s, entry); ok; ok = w.next(s, entry)) found.set(entry.pid, { parent: entry.parent, exe: entry.exe.toLowerCase() })
  w.close(s)
  return found
}

/** The windows on the screen: { h, pid, title }. */
function open(w) {
  const found = []
  w.each(h => {
    if (w.visible(h)) {
      const pid = [0], text = Buffer.alloc(1024)
      w.owner(h, pid)
      const n = w.title(h, text, 512)
      if (n > 0) found.push({ h, pid: pid[0], title: text.toString('utf16le', 0, n * 2) })
    }
    return true
  }, 0)
  return found
}

/** The window a program lives in: its console's own, else that of the nearest program above it that has one. */
function windowOf(pid, cwd) {
  const w = windows(), all = programs(w)
  if (!/claude|node|bun/.test(all.get(pid)?.exe || '')) return 0 // (it ended, and the number may be another program's now)
  // (Windows Terminal owns the hidden window of each console in it: that leads to the right one of several.)
  if (w.attach(pid)) {
    const h = w.console(), top = h ? w.ancestor(h, 3) : 0
    w.free()
    if (top && w.visible(top)) return top
  }
  const shown = open(w), folder = path.win32.basename(cwd || '').toLowerCase()
  for (let at = pid, steps = 0; at && steps < 20; steps++, at = all.get(at)?.parent) {
    if (['explorer.exe', 'services.exe', 'svchost.exe'].includes(all.get(at)?.exe)) break
    const mine = shown.filter(o => o.pid === at)
    // (An editor has one program for all its windows: the one that names the session's folder.)
    if (mine.length) return (mine.find(o => folder && o.title.toLowerCase().includes(folder)) || mine[0]).h
  }
  return 0
}

function bringForward(h) {
  const w = windows()
  if (w.minimized(h)) w.show(h, 9)
  return w.front(h)
}

/** False when its window was not found. `link` opens a link (Electron's shell.openExternal). */
async function reach({ id, cwd, from }, { folder, link }) {
  if (from === 'claude-desktop') {
    const known = recordOf(id, folder)?.hostSessionId, url = APP_ID.test(known) ? linkTo(known) : linkOf(id)
    if (!url) return false
    try { await link(url); return true } catch { return false }
  }
  if (process.platform !== 'win32') return false
  try {
    const pid = pidOf(id, folder), h = pid ? windowOf(pid, cwd) : 0
    return !!h && bringForward(h)
  } catch (error) { console.error(error); return false }
}

module.exports = { reach, pidOf, linkOf, appFolders, windowOf, bringForward }
