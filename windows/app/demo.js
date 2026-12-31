'use strict'
// The try-out: made-up sessions in place of Claude Code. Nothing runs, whatever is clicked.
const meow = (() => {
  const min = 60000
  let hear = () => {}, say = () => {}, hideOr = () => {}, hidden = false, connected = true, atStart = false, sessions = [], held = null, count = 0, timers = []
  const rank = s => s.id === held ? 1 : { asks: 0, error: 1, ready: 1, working: 2, seen: 3 }[s.mood]
  const hide = on => { hidden = on; hideOr(on) }
  const push = () => {
    sessions.sort((a, b) => rank(a) - rank(b) || b.since - a.since)
    hear({ connected, sessions: sessions.map(s => ({ ...s })), waiting: sessions.filter(s => ['asks', 'error', 'ready'].includes(s.mood)).length })
  }
  const last = (text, failed) => ({ kind: 'last', text, failed })
  const ask = card => ({ more: 0, said: '', ask: `demo-${++count}`, ...card })
  const session = (title, mood, line, minutes, card, place = 'Desktop app') => ({ id: `s${++count}`, title, mood, line, since: Date.now() - minutes * min, card, place })
  const tests = () => ask({ kind: 'permission', title: 'Run the project\u2019s tests', byClaude: true, detail: 'npm test', why: null, said: 'The login fix is ready. I want to run the tests before I go on.' })

  function begin() {
    timers.forEach(clearTimeout); timers = []; held = null; connected = true
    sessions = [
      session('Website: login page', 'asks', 'Allow npm test?', 0, tests()),
      session('Photo sorter', 'asks', 'How should I sort the photos?', 1, ask({ kind: 'questions', questions: [
        { text: 'How should I sort the photos?', multiple: false, options: [{ label: 'By date', note: 'One folder for each month' }, { label: 'By place', note: 'Photos without a place go in their own folder' }] },
        { text: 'What should I skip?', multiple: true, options: [{ label: 'Screenshots', note: '' }, { label: 'Copies', note: '' }, { label: 'Videos', note: '' }] }] }), 'Terminal'),
      session('Clean up old files', 'asks', 'Allow Remove-Item old -Recurse?', 3, ask({ kind: 'permission', title: 'Remove the old folder', byClaude: true, detail: 'Remove-Item old -Recurse -Force', said: '',
        why: 'This can delete or overwrite things. Open the session to look before you approve.' }), 'Terminal'),
      session('Monthly report', 'error', 'Hit an error', 6, last('', true)),
      session('Trip planner', 'ready', 'Finished', 9, last('The plan for the trip is ready.\n\nDay 1: the old town and the market.\nDay 2: the lake. The boat leaves at 10:00.\nDay 3: free, with two ideas if it rains.')),
      session('Recipe book', 'working', 'Working', 2, null, 'VS Code'),
      session('Budget table', 'seen', 'Finished', 75, last('The table adds up now. The mistake was in the March row.'))]
    push()
  }

  /** It goes to work, and finishes a few seconds later. */
  function work(s, text) {
    Object.assign(s, { mood: 'working', line: 'Working', card: null, since: Date.now() })
    push()
    timers.push(setTimeout(() => { Object.assign(s, { mood: 'ready', line: 'Finished', card: last(text), since: Date.now() }); push() }, 6000))
  }

  // The paw's menu and its questions, drawn here as Windows would.
  const el = (tag, text, className = '') => { const e = document.createElement(tag); e.textContent = text; e.className = className; return e }
  function menu() {
    const box = document.getElementById('menu')
    if (!box.hidden) { box.hidden = true; return }
    const waiting = sessions.filter(s => ['asks', 'error', 'ready'].includes(s.mood)).length
    box.replaceChildren(...Words.menu({ waiting, hidden, connected, atStart, version: '0.1.0' }).map(row => {
      if (!row) return el('hr', '')
      const b = el('button', `${row.checked ? '\u2713 ' : ''}${row.label}`)
      b.type = 'button'; b.disabled = !!row.off
      b.onclick = () => { box.hidden = true; choose[row.id]() }
      return b
    }))
    box.hidden = false
  }
  function question({ title, text, buttons, check }, yes) {
    const box = document.getElementById('question'), tick = el('input', ''), row = el('div', '', 'answers-row')
    tick.type = 'checkbox'
    buttons.forEach((name, i) => { const b = el('button', name); b.type = 'button'; b.onclick = () => { box.close(); if (!i) yes(tick.checked) }; row.append(b) })
    const label = el('label', ''); label.append(tick, check || '')
    box.replaceChildren(el('b', title), el('p', text), ...(check ? [label] : []), row)
    box.showModal()
  }
  const choose = {
    show: () => hide(false), hide: () => hide(true), atStart: () => { atStart = !atStart },
    connect: () => question(Words.connect, on => { atStart ||= on; begin(); hide(false); say(Words.connected) }),
    disconnect: () => question(Words.disconnect, () => { timers.forEach(clearTimeout); sessions = []; connected = false; hide(false); push(); say(Words.disconnected) }),
    quit: () => { hide(true); question({ title: 'Meow quit', text: 'On a real PC the paw would be gone too, and Claude Code goes on as usual. Open Meow again from the Start menu.', buttons: ['Open Meow again'] }, () => hide(false)) }
  }

  addEventListener('DOMContentLoaded', () => {
    begin()
    document.getElementById('again').onclick = () => { hide(false); begin() }
    document.getElementById('ask').onclick = () => { sessions.push(session('Garden website', 'asks', 'Allow npm run build?', 0, ask({ kind: 'permission', title: 'Build the site', byClaude: true, detail: 'npm run build', why: null, said: 'The new photos are in. I want to build the site to check them.' }))); push() }
    const tray = document.getElementById('tray')
    tray.onclick = () => hidden ? hide(false) : menu()
    tray.oncontextmenu = e => { e.preventDefault(); menu() }
    addEventListener('pointerdown', e => { if (!e.target.closest('#menu, #tray')) document.getElementById('menu').hidden = true })
    const clock = () => { const now = new Date(); document.getElementById('clock').textContent = now.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }); document.getElementById('day').textContent = now.toLocaleDateString('en-GB') }
    clock(); setInterval(clock, 10000)
  })

  return {
    onState: f => { hear = f; push() }, onSay: f => { say = f }, onHidden: f => { hideOr = f },
    act(what, value) {
      const s = sessions.find(s => what === 'answer' ? s.card?.ask === value.ask : s.id === value)
      if (what === 'answer' && s) work(s, value.what === 'deny' ? 'You said no, so I left it as it was.' : value.what === 'answers' ? `Done, the way you chose: ${Object.values(value.answers).flat().join(', ')}.` : 'It worked. Everything passed.')
      if (what === 'look' && s && s.mood !== 'seen') { held = s.id; s.mood = 'seen'; push() }
      if (what === 'close' && held) { held = null; push() }
      if (what === 'open') say('On a real PC this brings the session\u2019s window forward.')
      if (what === 'hide') hide(true)
      if (what === 'show') hide(false)
      if (what === 'connect') choose.connect()
    }
  }
})()
