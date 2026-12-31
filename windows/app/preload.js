'use strict'
// All that the window may do: hear how the sessions stand, and pass on a click.
const { contextBridge, ipcRenderer } = require('electron')
contextBridge.exposeInMainWorld('meow', {
  canHide: false, // (until there is a paw by the clock to bring it back)
  act: (what, value) => ipcRenderer.send('act', String(what), value),
  onState: hear => { ipcRenderer.on('state', (_, state) => hear(state)); ipcRenderer.send('act', 'ready') },
  onSay: hear => ipcRenderer.on('say', (_, text) => hear(text))
})
