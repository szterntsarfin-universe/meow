'use strict'
// All that the window may do: hear how the sessions stand, and pass on a click.
const { contextBridge, ipcRenderer } = require('electron')
const hear = name => f => ipcRenderer.on(name, (_, value) => f(value))
contextBridge.exposeInMainWorld('meow', {
  keeps: true, // (remembers where it stood)
  act: (what, value) => ipcRenderer.send('act', String(what), value),
  onState: f => { hear('state')(f); ipcRenderer.send('act', 'ready') },
  onSay: hear('say'),
  onWent: hear('went'),
  onHidden: hear('hidden')
})
