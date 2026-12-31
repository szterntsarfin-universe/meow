'use strict'
// The sessions and how each one stands, from what Claude Code tells. (The Mac's SessionStore.)
const path = require('node:path')
const { isDeepStrictEqual } = require('node:util')
const { parse, ending, tidy } = require('./asks')

const PLACES = { cli: 'Terminal', 'claude-desktop': 'Desktop app', 'claude-vscode': 'VS Code' }
const RANK = { asks: 0, error: 1, ready: 1, working: 2, seen: 3 }

class Store {
  /** `scripted`: also list runs nobody sits at (only for the tests). */
  constructor({ onChange = () => {}, scripted = false, now = Date.now } = {}) {
    Object.assign(this, { onChange, scripted, now })
    this.sessions = new Map()
    this.asks = [] // oldest first: { id, session, card, event, answer, at }
    this.held = null // a finished session whose card is open keeps its place in the list
    this.count = 0
  }

  // MARK: What Claude Code tells

  hear(p, entrypoint = '') {
    const id = p.session_id, event = p.hook_event_name
    if (typeof id !== 'string' || !id || (!this.scripted && entrypoint.startsWith('sdk'))) return
    this.settleAsks(p)
    let s = this.sessions.get(id)
    if (!s) {
      if (!['UserPromptSubmit', 'PreToolUse', 'PermissionRequest', 'Notification'].includes(event)) return
      const cwd = String(p.cwd || '')
      s = { id, title: path.win32.basename(cwd) || 'Claude session', named: false, place: PLACES[entrypoint] || 'Claude Code', from: entrypoint, cwd, state: 'working', since: this.now(), unseen: false, live: '', question: null, last: '' }
      this.sessions.set(id, s)
    }
    const own = !p.agent_id // (not one of its helpers)
    switch (event) {
      case 'UserPromptSubmit': {
        const first = String(p.prompt || '').split(/\r?\n/).map(l => l.trim()).find(Boolean)
        if (!s.named && first) { s.title = first.length > 46 ? first.slice(0, 45) + '\u2026' : first; s.named = true }
        s.question = null; s.last = ''
        this.set(s, 'working')
        break
      }
      case 'PreToolUse':
        if (own) s.question = String(p.tool_name).endsWith('__wrap_up') && p.tool_input?.ask
          ? { text: String(p.tool_input.ask), recap: String(p.tool_input.recap || ''), answers: (Array.isArray(p.tool_input.actions) ? p.tool_input.actions : []).filter(a => a?.label).map(a => ({ label: String(a.label), note: String(a.line || '') })) } : null
        if (['AskUserQuestion', 'ExitPlanMode'].includes(p.tool_name)) {
          this.set(s, 'waiting', p.tool_name === 'ExitPlanMode' ? 'Approve the plan?' : String(p.tool_input?.questions?.[0]?.question || 'Has a question'))
        } else if (s.state !== 'waiting' || (own && !this.waits(id))) this.set(s, 'working')
        break
      case 'PostToolUse': case 'PostToolUseFailure':
        if (s.state !== 'waiting' || (own && !this.waits(id))) this.set(s, 'working')
        break
      case 'PermissionRequest':
        this.set(s, 'waiting', this.waits(id) ? s.live : 'Needs your answer')
        break
      case 'Notification':
        if (['permission_prompt', 'elicitation_dialog', 'elicitation_url_dialog', 'agent_needs_input'].includes(p.notification_type)) {
          if (s.state !== 'waiting') this.set(s, 'waiting', 'Needs your answer')
        } else if (p.notification_type === 'idle_prompt' && s.state === 'working') { this.set(s, 'done'); s.unseen = false } // (it was interrupted: the user knows)
        break
      case 'Stop':
        s.question = s.question || ending(p.last_assistant_message)
        if (p.last_assistant_message) s.last = tidy(String(p.last_assistant_message))
        if (s.question) this.set(s, 'waiting', s.question.text); else this.set(s, 'done')
        break
      case 'StopFailure': this.set(s, 'failed'); break
      case 'SessionEnd': this.sessions.delete(id); if (this.held === id) this.held = null; break
    }
    this.changed()
  }

  set(s, state, live = '') {
    if (s.state !== state) { s.since = this.now(); s.unseen = state !== 'working' }
    s.state = state
    s.live = live
  }

  // MARK: Asks

  waits(session) { return this.asks.some(a => a.session === session) }

  /** Takes a held request. False when a card cannot answer it: then only Claude asks. */
  take(event, answer, entrypoint = '') {
    const card = typeof event.session_id === 'string' && (this.scripted || !entrypoint.startsWith('sdk')) && parse(event)
    if (!card) return false
    this.asks.push({ id: `ask-${++this.count}`, session: event.session_id, card, event, answer, at: this.now() })
    const s = this.sessions.get(event.session_id)
    if (s) { this.set(s, 'waiting', this.asks.find(a => a.session === s.id).card.live); this.changed() }
    return true
  }

  /** What a session does next tells that its ask was answered in Claude. */
  settleAsks(p) {
    for (const ask of this.asks.filter(a => a.session === p.session_id)) {
      const e = p.hook_event_name, input = ask.event.tool_input
      const over = ['Stop', 'StopFailure', 'UserPromptSubmit', 'SessionEnd'].includes(e) ||
        (['PostToolUse', 'PostToolUseFailure'].includes(e) && p.tool_name === ask.event.tool_name &&
          (p.tool_name === 'AskUserQuestion' ? isDeepStrictEqual(p.tool_input?.questions, input.questions) : isDeepStrictEqual(p.tool_input, input))) ||
        // Its next step: it was told no. (Calls made together with this one come within a moment of it.)
        (e === 'PreToolUse' && (p.agent_id || '') === (ask.event.agent_id || '') && this.now() - ask.at > 2000)
      if (over) this.finish(ask, null, false)
    }
  }

  /** Its request has gone: answered in Claude, stopped or closed. */
  gone(event) { const ask = this.asks.find(a => a.event === event); if (ask) { this.drop(ask); this.changed() } }

  drop(ask) {
    this.asks = this.asks.filter(a => a !== ask)
    const s = this.sessions.get(ask.session), next = this.asks.find(a => a.session === ask.session)
    if (s && next) s.live = next.card.live
  }

  finish(ask, decision, answered = true) {
    this.drop(ask)
    ask.answer(decision)
    const s = this.sessions.get(ask.session)
    if (answered && s && !this.waits(s.id)) this.set(s, 'working')
    this.changed()
  }

  /** The user answered on a card. What may not be allowed from here is not, whatever the window says. */
  answer(id, what, answers) {
    const ask = this.asks.find(a => a.id === id)
    if (!ask) return false
    if (what === 'deny') { this.finish(ask, { behavior: 'deny', message: 'The user pressed Deny in Meow.' }); return true }
    if (what === 'allow' && ask.card.kind === 'permission' && ask.card.why === null) { this.finish(ask, { behavior: 'allow' }); return true }
    if (what === 'answers' && ask.card.kind === 'questions' && answers) {
      const given = {}
      for (const q of ask.card.questions) {
        const picked = Array.isArray(answers[q.text]) ? q.options.map(o => o.label).filter(l => answers[q.text].includes(l)) : []
        if (!picked.length || (!q.multiple && picked.length > 1)) return false
        given[q.text] = picked.join(', ')
      }
      this.finish(ask, { behavior: 'allow', updatedInput: { ...ask.event.tool_input, answers: given } })
      return true
    }
    return false
  }

  // MARK: What the window shows

  mood(s) {
    if (s.state === 'waiting') return 'asks'
    if (s.state === 'working') return 'working'
    return !s.unseen ? 'seen' : s.state === 'failed' ? 'error' : 'ready'
  }

  /** The user looks at a finished session: gray from now on, in its place until its card closes. */
  look(id) { const s = this.sessions.get(id); if (s && ['done', 'failed'].includes(s.state)) { if (s.unseen) this.held = id; s.unseen = false; this.changed() } }
  /** The user went to it: a finished turn, or the question at its end, was seen there. */
  visit(id) {
    const s = this.sessions.get(id)
    if (!s) return
    if (s.state === 'waiting' && s.question && !this.waits(id)) { this.set(s, 'done'); s.question = null }
    if (s.state !== 'waiting') s.unseen = false
    this.changed()
  }

  /** Disconnected: nothing more will be heard of any of them. */
  clear() { for (const ask of [...this.asks]) this.finish(ask, null, false); this.sessions.clear(); this.held = null; this.changed() }

  letGo() { if (this.held) { this.held = null; this.changed() } }

  state() {
    const rank = s => s.id === this.held && this.mood(s) === 'seen' ? RANK.ready : RANK[this.mood(s)]
    const list = [...this.sessions.values()].sort((a, b) => rank(a) - rank(b) || b.since - a.since || (a.id < b.id ? -1 : 1))
    return {
      sessions: list.map(s => {
        const asks = this.asks.filter(a => a.session === s.id), mood = this.mood(s)
        return { id: s.id, title: s.title, place: s.place, mood, since: s.since,
          line: { waiting: s.live || 'Needs your answer', working: 'Working', failed: 'Hit an error', done: 'Finished' }[s.state],
          card: asks.length ? { ...asks[0].card, ask: asks[0].id, more: asks.length - 1 }
            : s.state === 'waiting' ? { kind: 'elsewhere', ...(s.question || { text: s.live, recap: '', answers: [] }) }
              : s.state === 'working' ? null : { kind: 'last', text: s.last, failed: s.state === 'failed' } }
      }),
      waiting: list.filter(s => ['asks', 'ready', 'error'].includes(this.mood(s))).length
    }
  }

  changed() { this.onChange() }
}

module.exports = { Store }
