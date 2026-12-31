'use strict'
// What the user sees and clicks. `meow` (from preload.js, or demo.js in the try-out) brings the sessions and takes the
// clicks. Nothing opens by itself: the list opens under the mouse, a card and a minimized Meow only on a click.
{
  const SHOWN = 4, ARM = 450
  const root = document.getElementById('meow')
  let state = { sessions: [], waiting: 0, connected: true }, hidden = false, leaving = 0
  const kept = (() => { try { return meow.keeps && JSON.parse(localStorage.getItem('meow')) || {} } catch { return {} } })()
  let open = false, mini = kept.mini === true, all = false, shown = null, top = Number.isFinite(kept.top) ? kept.top : 150, drag = null, closing = 0, inside = null, moved = false
  const rows = new Map()

  const el = (tag, className = '', text = '') => { const e = document.createElement(tag); if (className) e.className = className; if (text) e.textContent = text; return e }
  const icon = (label, d, act) => { const b = el('button', 'icon'); b.type = 'button'; b.setAttribute('aria-label', label); b.title = label; b.innerHTML = `<svg viewBox="0 0 12 12" aria-hidden="true"><path d="${d}"/></svg>`; b.onclick = act; return b }
  const X = 'M2 2l8 8M10 2l-8 8'
  const hit = (tag, id) => { const e = el(tag); e.id = id; e.dataset.hit = ''; e.hidden = true; return e }

  const panel = hit('section', 'panel'), head = el('div', 'head'), list = el('div', 'rows'), more = el('button', 'more'), empty = el('div', 'empty')
  panel.setAttribute('aria-label', 'Meow'); more.type = 'button'
  more.innerHTML = '<i><svg viewBox="0 0 12 12" aria-hidden="true"><path d="M2 4l4 4 4-4"/></svg><u style="text-decoration:none"></u></i><span></span>'
  head.append(Cats.paw(), el('b', '', 'Meow'), icon('Minimize', 'M1 6h10', () => { close(); setOpen(false); mini = true; keep(); draw() }))
  head.append(icon('Hide Meow', X, () => { close(); setOpen(false); meow.act('hide') }))
  panel.append(head, el('div', 'rule'), list, empty, more)
  const small = hit('button', 'mini'), count = el('span', 'count')
  small.type = 'button'; small.append(Cats.paw(), count)
  const card = hit('section', 'card'), toast = hit('div', 'toast')
  toast.setAttribute('role', 'status')
  const link = el('button', 'do main', 'Connect to Claude Code'); link.type = 'button'; link.onclick = () => { setOpen(false); meow.act('connect') }
  empty.append(el('span'), link)
  // What the x says: how to get it back.
  const gone = hit('section', 'gone'), ways = el('ul'), choose = el('div', 'buttons')
  for (const way of ['Click the pink paw by the clock', 'No paw there? Click the small ^ arrow next to the clock', 'Or open Meow again from the Start menu']) ways.append(el('li', '', way))
  for (const [text, act] of [['OK', () => { gone.hidden = true }], ['Undo', () => meow.act('show')]]) { const b = el('button', text === 'OK' ? 'do main' : 'do', text); b.type = 'button'; b.onclick = act; choose.append(b) }
  gone.append(el('b', '', 'Meow is hidden'), el('div', 'small', 'To bring it back:'), ways, choose)
  root.append(panel, small, card, toast, gone)

  const keep = () => { if (meow.keeps) try { localStorage.setItem('meow', JSON.stringify({ mini, top })) } catch {} }

  // MARK: Drawing

  const ago = since => { const m = Math.floor((Date.now() - since) / 60000); return m < 1 ? 'now' : m < 60 ? `${m} min` : m < 1440 ? `${Math.floor(m / 60)} h` : `${Math.floor(m / 1440)} d` }

  function draw() {
    if (hidden) { panel.hidden = small.hidden = card.hidden = toast.hidden = true; if (!gone.hidden) place(); return }
    gone.hidden = true; panel.hidden = mini; small.hidden = !mini
    count.hidden = !state.waiting; count.textContent = state.waiting > 9 ? '9+' : state.waiting
    small.setAttribute('aria-label', `Open Meow, ${state.waiting} waiting for you`)
    panel.classList.toggle('open', open)
    const visible = all ? state.sessions : state.sessions.slice(0, SHOWN), keep = new Set(visible.map(s => s.id))
    for (const [id, row] of rows) if (!keep.has(id)) { row.remove(); rows.delete(id) }
    visible.forEach((s, i) => {
      let row = rows.get(s.id)
      if (!row) {
        row = el('button', 'row'); row.type = 'button'
        const words = el('div', 'words'), note = el('div', 'note')
        words.append(el('div', 'title'), note); note.append(el('em'), document.createTextNode(''))
        row.append(words); row.onclick = () => pick(s.id)
        rows.set(s.id, row)
      }
      if (row.dataset.mood !== s.mood) { row.dataset.mood = s.mood; row.querySelector('.cat')?.remove(); row.prepend(Cats.cat(s.mood)) }
      const name = `row ${s.mood}${shown === s.id ? ' on' : ''}`, rest = ` \u00b7 ${ago(s.since)} \u00b7 ${s.place}`
      if (row.className !== name) row.className = name
      const [title, note] = row.querySelector('.words').children
      if (title.textContent !== s.title) title.textContent = s.title
      if (note.firstChild.textContent !== s.line) note.firstChild.textContent = s.line
      if (note.lastChild.data !== rest) note.lastChild.data = rest
      row.setAttribute('aria-label', `${s.title}: ${s.line}`)
      if (list.children[i] !== row) list.insertBefore(row, list.children[i] || null)
    })
    empty.hidden = state.sessions.length > 0
    link.hidden = state.connected !== false
    empty.firstChild.textContent = link.hidden ? 'No Claude Code sessions yet. One shows up here at its first message.' : 'Meow is not connected to Claude Code, so it has nothing to show yet.'
    const left = state.sessions.length - SHOWN
    more.hidden = left <= 0; more.classList.toggle('less', all)
    more.querySelector('u').textContent = all ? '' : left
    more.lastChild.textContent = all ? 'Show less' : `Show ${left} more`
    drawCard()
    place()
  }

  function place() {
    const room = root.clientHeight, at = (e, y) => { e.style.top = Math.max(12, Math.min(y, room - e.offsetHeight - 12)) + 'px' }
    at(mini ? small : panel, top)
    if (!card.hidden) at(card, (mini ? small : panel).offsetTop)
    if (!gone.hidden) at(gone, top)
    // (Beside the strip, but under the open list: it never lies over it.)
    toast.classList.toggle('under', open)
    if (!toast.hidden) at(toast, open ? panel.offsetTop + panel.offsetHeight + 8 : (mini ? small : panel).offsetTop)
  }

  // MARK: The card

  let drawn = '', armed = false, step = 0, picked = {}
  function drawCard() {
    const s = state.sessions.find(s => s.id === shown)
    if (shown && !s?.card) { shown = null; meow.act('close') }
    if (!shown) { card.hidden = true; card.replaceChildren(); drawn = ''; return }
    const c = s.card, key = JSON.stringify([s.id, s.title, c])
    if (key === drawn) return
    drawn = key; step = 0; picked = {}
    // (A card that comes up under a click meant for something else does not take that click.)
    armed = false
    setTimeout(() => { if (drawn === key) { armed = true; for (const b of card.querySelectorAll('[data-arm]')) b.disabled = b.dataset.arm === 'wait' } }, ARM)
    fill(s, c)
  }

  function fill(s, c) {
    const q = c.kind === 'questions' ? c.questions[step] : null
    const who = { permission: `${s.title} wants to`, questions: `${s.title} has a question${q && c.questions.length > 1 ? ` (${step + 1} of ${c.questions.length})` : ''}` }[c.kind] || `${s.title} \u00b7 ${s.place}`
    const what = { permission: c.title, questions: q?.text, elsewhere: c.text || s.line, last: c.failed ? 'Hit an error' : 'Finished' }[c.kind]
    const headline = el('div', 'top'), words = el('div')
    words.append(el('div', 'who', who), el('div', 'what', what))
    if (c.more) words.append(el('div', 'small', `${c.more} more waiting`))
    headline.append(Cats.cat(c.kind === 'last' ? (c.failed ? 'error' : 'ready') : 'asks'), words, icon(c.kind === 'last' ? 'Close' : 'Close: it goes on waiting', X, close))
    const parts = [headline]
    const button = (text, main, act, arm) => { const b = el('button', main ? 'do main' : 'do', text); b.type = 'button'; b.onclick = act; if (arm) { b.dataset.arm = arm === true ? '' : arm; b.disabled = !armed || arm === 'wait' } return b }
    const send = (what, answers) => { if (armed) meow.act('answer', { ask: c.ask, what, answers }) }
    const toSession = main => button('Open session', main, () => meow.act('open', s.id))
    const buttons = el('div', 'buttons')
    if (c.said) parts.push(el('div', 'small', 'What Claude said just before'), el('div', 'box said', c.said))
    if (c.kind === 'permission') {
      parts.push(el('div', 'small', 'Exactly what will run'), el('div', 'box code', c.detail))
      if (c.byClaude) parts.push(el('div', 'small', 'The title above was written by Claude'))
      if (c.why) { parts.push(el('div', 'warn', c.why)); buttons.append(toSession(true), button('Deny', false, () => send('deny'), true)) }
      else buttons.append(button('Allow once', true, () => send('allow'), true), button('Deny', false, () => send('deny'), true), toSession(false))
    } else if (c.kind === 'questions') {
      const mine = picked[q.text] || [], choices = el('div', 'choices')
      for (const o of q.options) {
        const b = el('button', 'choice'), on = mine.includes(o.label)
        b.type = 'button'; b.append(el('b', '', o.label)); if (o.note) b.append(el('span', 'small', o.note))
        b.setAttribute('aria-pressed', on)
        b.onclick = () => { picked[q.text] = on ? mine.filter(l => l !== o.label) : q.multiple ? [...mine, o.label] : [o.label]; fill(s, c); place() }
        choices.append(b)
      }
      parts.push(choices)
      if (q.multiple) parts.push(el('div', 'small', 'You can pick more than one'))
      const last = step + 1 === c.questions.length
      buttons.append(button(last ? 'Send' : 'Next', true, () => { if (last) send('answers', picked); else { step++; fill(s, c); place() } }, mine.length ? true : 'wait'))
      if (step) buttons.append(button('Back', false, () => { step--; fill(s, c); place() }))
      buttons.append(toSession(false))
    } else if (c.kind === 'elsewhere') {
      if (c.recap) parts.push(el('div', 'small', c.recap))
      if (c.answers?.length) { const ul = el('ul', 'answers'); for (const a of c.answers) { const li = el('li', '', a.label); if (a.note) li.append(el('div', 'small', a.note)); ul.append(li) } parts.push(ul) }
      buttons.append(toSession(true))
    } else {
      if (c.text) parts.push(el('div', 'small', 'Last message'), el('div', 'box', c.text))
      else parts.push(el('div', '', 'Meow can\u2019t see this message. Open the session to read it.'))
      buttons.append(toSession(true), button('Close', false, close))
    }
    card.replaceChildren(...parts, buttons)
    card.setAttribute('aria-label', what)
    card.hidden = false
  }

  function pick(id) {
    if (moved) return
    const s = state.sessions.find(s => s.id === id)
    if (shown === id) return close()
    if (!s?.card) return say('Still working. Nothing to answer yet.')
    toast.hidden = true
    if (shown) meow.act('close')
    shown = id
    setOpen(false) // (the card stands beside the strip)
    draw()
    if (s.card.kind === 'last') meow.act('look', id)
  }
  function close() { armed = false; if (!shown) return; shown = null; meow.act('close'); draw() }

  let hushed = 0
  function say(text) { toast.textContent = text; toast.hidden = false; place(); clearTimeout(hushed); hushed = setTimeout(() => { toast.hidden = true }, 4000) }

  // MARK: The mouse. (On Windows this window lies over everything: only Meow's own pieces take the mouse.)

  function setOpen(on) { clearTimeout(closing); closing = 0; if (open === on) return; open = on; if (!on) { all = false; list.scrollTop = 0 } draw() }

  document.addEventListener('mousemove', e => {
    const over = e.target.closest?.('[data-hit]') || null, takes = !!over || !!drag
    if (takes !== inside) { inside = takes; meow.act('mouse', takes) }
    // (Beside an open card the strip stays a strip: the list would cover the card.)
    if (over === panel && !shown) { clearTimeout(closing); closing = 0; setOpen(true) }
    else if (open && !drag && !closing) closing = setTimeout(() => setOpen(false), 300)
  })
  document.documentElement.addEventListener('mouseleave', () => { if (inside && !drag) { inside = false; meow.act('mouse', false) } if (open && !drag) setOpen(false) })

  small.onclick = () => { mini = false; keep(); toast.hidden = true; draw(); setOpen(true) }
  more.onclick = () => { all = !all; draw() }

  head.addEventListener('pointerdown', e => { if (e.button || e.target.closest('button')) return; drag = { y: e.clientY, top: panel.offsetTop }; moved = false; head.setPointerCapture(e.pointerId); head.classList.add('held') })
  head.addEventListener('pointermove', e => { if (!drag) return; if (Math.abs(e.clientY - drag.y) > 3) moved = true; top = drag.top + e.clientY - drag.y; place() })
  const drop = () => { if (!drag) return; drag = null; top = panel.offsetTop; keep(); head.classList.remove('held'); setTimeout(() => { moved = false }) }
  head.addEventListener('pointerup', drop); head.addEventListener('pointercancel', drop)

  addEventListener('resize', place)
  setInterval(draw, 30000)
  meow.onState(next => { state = next; draw() })
  meow.onSay(say)
  meow.onWent?.(close) // (the session is in front now: its card would be in the way)
  meow.onHidden(now => {
    if (now === hidden) return
    if (now) { close(); setOpen(false) }
    hidden = now; gone.hidden = !now
    clearTimeout(leaving)
    if (now) leaving = setTimeout(() => { gone.hidden = true }, 20000)
    draw()
  })
}
