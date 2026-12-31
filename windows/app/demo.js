'use strict'
// The try-out: made-up sessions in place of Claude Code. Nothing runs, whatever is clicked.
const meow = (() => {
  const min = 60000
  let hear = () => {}, say = () => {}, hideOr = () => {}, sessions = [], held = null, count = 0, timers = []
  const rank = s => s.id === held ? 1 : { asks: 0, error: 1, ready: 1, working: 2, seen: 3 }[s.mood]
  const push = () => {
    sessions.sort((a, b) => rank(a) - rank(b) || b.since - a.since)
    hear({ sessions: sessions.map(s => ({ ...s })), waiting: sessions.filter(s => ['asks', 'error', 'ready'].includes(s.mood)).length })
  }
  const last = (text, failed) => ({ kind: 'last', text, failed })
  const ask = card => ({ more: 0, said: '', ask: `demo-${++count}`, ...card })
  const session = (title, mood, line, minutes, card, place = 'Desktop app') => ({ id: `s${++count}`, title, mood, line, since: Date.now() - minutes * min, card, place })
  const tests = () => ask({ kind: 'permission', title: 'Run the project\u2019s tests', byClaude: true, detail: 'npm test', why: null, said: 'The login fix is ready. I want to run the tests before I go on.' })

  function begin() {
    timers.forEach(clearTimeout); timers = []; held = null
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

  addEventListener('DOMContentLoaded', () => {
    begin()
    document.getElementById('again').onclick = () => { hideOr(false); begin() }
    document.getElementById('ask').onclick = () => { sessions.push(session('Garden website', 'asks', 'Allow npm run build?', 0, ask({ kind: 'permission', title: 'Build the site', byClaude: true, detail: 'npm run build', why: null, said: 'The new photos are in. I want to build the site to check them.' }))); push() }
    document.getElementById('tray').onclick = () => hideOr(false)
    const clock = () => { const now = new Date(); document.getElementById('clock').textContent = now.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }); document.getElementById('day').textContent = now.toLocaleDateString('en-GB') }
    clock(); setInterval(clock, 10000)
  })

  return {
    canHide: true,
    onState: f => { hear = f; push() }, onSay: f => { say = f }, onHidden: f => { hideOr = f },
    act(what, value) {
      const s = sessions.find(s => what === 'answer' ? s.card?.ask === value.ask : s.id === value)
      if (what === 'answer' && s) work(s, value.what === 'deny' ? 'You said no, so I left it as it was.' : value.what === 'answers' ? `Done, the way you chose: ${Object.values(value.answers).flat().join(', ')}.` : 'It worked. Everything passed.')
      if (what === 'look' && s && s.mood !== 'seen') { held = s.id; s.mood = 'seen'; push() }
      if (what === 'close' && held) { held = null; push() }
      if (what === 'open') say('On a real PC this opens the session\u2019s window. That part comes in the next step.')
      if (what === 'hide') hideOr(true)
    }
  }
})()
