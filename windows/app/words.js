'use strict'
// The paw's menu and the questions Meow asks, in one place: the app and the try-out show the same.
;(function (root, make) { if (typeof module === 'object') module.exports = make(); else root.Words = make() })(this, () => ({
  /** now: { waiting, hidden, connected, atStart, version }. A row: { id, label, checked?, off? }, or null for a line. */
  menu: now => [
    { id: 'count', off: true, label: !now.connected ? 'Not connected to Claude Code' : now.waiting ? `${now.waiting} waiting for you` : 'Nothing is waiting for you' },
    null,
    now.hidden ? { id: 'show', label: 'Show Meow' } : { id: 'hide', label: 'Hide Meow' },
    { id: 'atStart', label: 'Start with Windows', checked: now.atStart },
    now.connected ? { id: 'disconnect', label: 'Disconnect from Claude Code\u2026' } : { id: 'connect', label: 'Connect to Claude Code\u2026' },
    null,
    { id: 'version', off: true, label: `Meow ${now.version}` },
    { id: 'quit', label: 'Quit Meow' }
  ],
  connect: {
    title: 'Connect Meow to Claude Code?',
    text: 'Meow adds a few lines to Claude Code\u2019s settings on this computer, so Claude Code tells it when a session works, asks or finishes.\n\n' +
      '\u2022 You can answer Claude Code\u2019s questions from Meow.\n\u2022 Nothing leaves this computer.\n\u2022 Meow keeps a copy of your settings first, and Disconnect takes its lines out again.',
    check: 'Start Meow when Windows starts', buttons: ['Connect', 'Not now']
  },
  disconnect: {
    title: 'Disconnect Meow from Claude Code?',
    text: 'Meow takes its lines out of Claude Code\u2019s settings and leaves the rest as it is. Claude Code goes on working, and the cats stop updating.',
    buttons: ['Disconnect', 'Cancel']
  },
  unreadable: { title: 'Meow changed nothing', text: 'It could not read or change Claude Code\u2019s settings file, so it left it as it was. The file is:\n', buttons: ['OK'] },
  busy: { title: 'Meow could not start', text: 'Other programs use the connections Meow needs. Restart the computer and open Meow again.', buttons: ['OK'] },
  connected: 'Connected. A session shows up at its next message. If one doesn\u2019t, close it and open it again.',
  disconnected: 'Disconnected. Meow\u2019s lines are out of Claude Code\u2019s settings.',
  lost: 'Meow can\u2019t find this session\u2019s window. It may be closed.'
}))
