'use strict'
// What a card shows: a permission with the exact call, Claude's multiple-choice questions, or a question that can only
// be answered in Claude. (The Mac's AskCenter.swift.)
const fs = require('node:fs')
const { verdict } = require('./rules')

/** The card for a PermissionRequest, or null when Meow cannot answer it (a plan is read in Claude). */
function parse(event) {
  const { tool_name: tool, tool_input: input } = event
  if (typeof tool !== 'string' || !input || typeof input !== 'object' || tool === 'ExitPlanMode') return null
  const said = lastWords(event.transcript_path)
  if (tool === 'AskUserQuestion') {
    const questions = questionsIn(input)
    return questions && { kind: 'questions', questions, said, live: questions[0].text }
  }
  const own = typeof input.description === 'string' ? input.description.trim() : ''
  const byClaude = ['Bash', 'PowerShell'].includes(tool) && !!own
  const detail = detailOf(tool, input)
  return { kind: 'permission', title: byClaude ? own : titleOf(tool), byClaude, detail, why: verdict(tool, input, event.cwd), said,
    live: `Allow ${brief(input.command ?? titleOf(tool).toLowerCase())}?` }
}

const brief = text => { const line = String(text).split('\n')[0]; return line.length > 32 ? line.slice(0, 31) + '\u2026' : line }

function questionsIn(input) {
  if (!Array.isArray(input.questions) || !input.questions.length) return null
  const read = []
  for (const q of input.questions) {
    const options = (Array.isArray(q?.options) ? q.options : []).filter(o => typeof o?.label === 'string')
      .map(o => ({ label: o.label, note: typeof o.description === 'string' ? o.description : '' }))
    if (typeof q?.question !== 'string' || !q.question || !options.length) return null // (only words would answer it)
    read.push({ text: q.question, options, multiple: q.multiSelect === true })
  }
  // (Answers go by the question's text: two alike could not be told apart.)
  return new Set(read.map(q => q.text)).size === read.length ? read : null
}

function titleOf(tool) {
  const known = { Bash: 'Run a command', PowerShell: 'Run a command', Read: 'Read a file', NotebookRead: 'Read a file', Glob: 'Search your files',
    Grep: 'Search your files', LS: 'Search your files', Write: 'Write a file', Edit: 'Change a file', MultiEdit: 'Change a file',
    NotebookEdit: 'Change a file', WebSearch: 'Search the web', WebFetch: 'Open a web page' }
  return Object.hasOwn(known, tool) ? known[tool] : `Use ${tool.split('__').at(-1)}`
}

/** The exact call: the whole command or path, or everything a tool was given. */
function detailOf(tool, input) {
  if (tool === 'Write' && typeof input.content === 'string') return `${input.file_path}\n\n${input.content}`
  if (tool === 'Edit' && typeof input.old_string === 'string') return `${input.file_path}\n\nReplace:\n${input.old_string}\n\nWith:\n${input.new_string}`
  const key = { Bash: 'command', PowerShell: 'command', Read: 'file_path', NotebookRead: 'notebook_path', WebFetch: 'url', WebSearch: 'query' }[tool]
  return typeof input[key] === 'string' ? input[key] : JSON.stringify(input, null, 2)
}

/** Claude's last words in the session's own file, read from the end of it, on this computer. */
function lastWords(file) {
  let text = ''
  try {
    const fd = fs.openSync(file, 'r')
    try {
      const size = fs.fstatSync(fd).size, length = Math.min(size, 262144), data = Buffer.alloc(length)
      fs.readSync(fd, data, 0, length, size - length)
      text = data.toString('utf8')
    } finally { fs.closeSync(fd) }
  } catch { return '' }
  for (const line of text.split('\n').reverse()) {
    let entry
    try { entry = JSON.parse(line) } catch { continue }
    const content = entry?.message?.content, parts = Array.isArray(content) ? content : []
    // (What the user wrote comes after anything Claude said before it. A tool's result does not count.)
    if (entry?.type === 'user' && (typeof content === 'string' || parts.some(p => p.type === 'text'))) return ''
    if (entry?.type !== 'assistant' || entry.isSidechain) continue
    const words = parts.filter(p => p.type === 'text').map(p => p.text).join('\n')
    if (words) return tidy(words)
  }
  return ''
}
const tidy = text => text.replaceAll('**', '').trim()

/** The last line of Claude's message, when it asks something. */
function ending(message) {
  const line = String(message || '').split(/\r?\n/).filter(l => l.trim()).at(-1) || ''
  const text = line.replaceAll('**', '').replace(/^[ \t*_#>-]+|[ \t*_#>-]+$/g, '')
  return text.endsWith('?') && text.length > 1 ? { text, recap: '', answers: [] } : null
}

module.exports = { parse, ending, tidy }
