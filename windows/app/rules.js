'use strict'
// Whether a card may offer "Allow once". Yes only for calls on a short list of known, harmless ones; anything else, and
// anything this cannot read with certainty, sends the user to Claude. The Mac's rules (Sources/Meow/AskRules.swift),
// and what is different on Windows: PowerShell, network paths, and other names for the same file.
const fs = require('node:fs')
const path = require('node:path')

const OK = null
const DELETES = 'This can delete or overwrite things. Open the session to look before you approve.'
const SENDS = 'This can send or publish something. Open the session to look before you approve.'
const SECRETS = 'This may read passwords or keys. Open the session to look before you approve.'
const UNKNOWN = 'Meow doesn\u2019t know this one. Open the session to look before you approve.'

/** Null when "Allow once" may be offered, else the reason it is not. */
function verdict(tool, input, cwd = '') {
  switch (tool) {
    case 'Bash': case 'PowerShell':
      if (typeof input.command !== 'string' || (input.dangerouslyDisableSandbox !== undefined && input.dangerouslyDisableSandbox !== false)) return UNKNOWN
      return shell(input.command, tool === 'PowerShell')
    case 'Read': case 'Glob': case 'Grep': case 'LS': case 'NotebookRead': {
      const words = Object.values(input).filter(v => typeof v === 'string')
      return words.some(namesSecret) ? SECRETS : words.some(onNetwork) ? UNKNOWN : OK
    }
    case 'WebSearch': return OK
    case 'Write': case 'Edit': case 'MultiEdit': case 'NotebookEdit': {
      const file = input.file_path ?? input.notebook_path
      return typeof file === 'string' ? change(file, tool === 'Write', cwd) : UNKNOWN
    }
  }
  const name = tool.toLowerCase()
  if (['delete', 'remove', 'trash', 'clear'].some(w => name.includes(w))) return DELETES
  if (['send', 'create', 'post', 'publish', 'share', 'reply', 'update', 'forward'].some(w => name.includes(w))) return SENDS
  return UNKNOWN
}

// MARK: Files

/** (Opening one tells another computer who the user is.) */
const onNetwork = text => /^[\\/]{2}/.test(text.trim())

/** The real place of a file that may not exist yet: links in the folders above it are followed. */
function real(file) {
  const rest = []
  for (let at = file; ; at = path.dirname(at)) {
    try { return path.join(fs.realpathSync.native(at), ...rest) } catch { rest.unshift(path.basename(at)) }
    if (path.dirname(at) === at) return file
  }
}

/** A change inside the session's own folder, to an ordinary file: not a hidden one (settings, hooks, git), and not one that would be replaced whole. */
function change(file, whole, cwd) {
  if (!cwd || onNetwork(file) || onNetwork(cwd)) return UNKNOWN
  const base = real(path.resolve(cwd)), full = real(path.resolve(cwd, file)), inside = path.relative(base, full)
  if (path.dirname(base) === base || !inside || path.isAbsolute(inside)) return UNKNOWN
  // (Windows: "GIT~1" is a short name for ".git", "a.txt:b" a hidden part of a file, and a dot or space at the end is dropped.)
  if (inside.split(/[\\/]/).some(part => part.startsWith('.') || /[~:]|[. ]$/.test(part))) return UNKNOWN
  let there = true
  try { fs.lstatSync(full) } catch { there = false }
  return whole && there ? DELETES : OK
}

const SECRET_WORDS = ['.env', '.ssh', '.aws', '.gnupg', '.netrc', '.pem', 'id_rsa', 'id_ed25519', 'credential', 'secret',
  'password', 'passwd', 'token', 'keychain', 'cookies', 'private']
const namesSecret = text => SECRET_WORDS.some(word => text.toLowerCase().includes(word))

// MARK: Shell commands

const DELETING = ['rm', 'rmdir', 'unlink', 'trash', 'shred', 'dd', 'mkfs', 'diskpart', 'format', 'truncate', 'mv', 'del', 'erase', 'rd', 'ri', 'move',
  'remove-item', 'clear-content', 'move-item', 'set-content', 'out-file', '-delete', 'clean', 'reset', 'drop']
const SENDING = ['curl', 'wget', 'ssh', 'scp', 'sftp', 'rsync', 'nc', 'ftp', 'mail', 'sendmail', 'gh', 'iwr', 'irm', 'invoke-webrequest',
  'invoke-restmethod', 'start-bitstransfer', 'push', 'publish', 'deploy']
const READING = ['ls', 'pwd', 'cat', 'head', 'tail', 'wc', 'grep', 'which', 'whoami', 'stat', 'du', 'df', 'echo', 'cd', 'basename', 'dirname', 'true']
const READING_PS = ['ls', 'dir', 'gci', 'get-childitem', 'pwd', 'get-location', 'cat', 'type', 'gc', 'get-content', 'echo', 'write-output', 'cd',
  'set-location', 'select-string', 'select-object', 'sort-object', 'measure-object', 'test-path', 'whoami']
const GIT_READING = ['status', 'log', 'diff', 'show', 'rev-parse', 'ls-files']
const CHECKS = ['test', 'lint', 'build', 'typecheck', 'check']
const QUIET_FLAGS = ['-v', '-q', '-x', '--verbose', '--quiet', '--run', '--watch=false']

function shell(command, powershell) {
  const parts = split(command, powershell)
  if (!parts || !parts.length) return guess(command)
  for (const words of parts) {
    const found = one(words, powershell)
    if (found) return found === UNKNOWN ? guess(command) : found
  }
  return OK
}

function one([first, ...rest], powershell) {
  if (!first) return UNKNOWN
  const name = powershell ? first.toLowerCase() : first
  if (rest.some(namesSecret)) return SECRETS
  if (rest.some(onNetwork)) return UNKNOWN
  // (PowerShell reads more than files this way: "Env:" and "HKCU:" are places too.)
  if (powershell && rest.some(w => w.includes(':') && !/^[a-z]:[\\/][^:]*$/i.test(w))) return UNKNOWN
  if ((powershell ? READING_PS : READING).includes(name)) return OK
  switch (name) {
    case 'git':
      return GIT_READING.includes(rest[0]) && !rest.some(w => /^--(output|ext|textconv)/.test(w)) ? OK : UNKNOWN
    case 'npm': case 'pnpm': case 'yarn': case 'bun': {
      const task = rest[0] === 'run' ? rest.slice(1) : rest
      return CHECKS.includes(task[0]) ? plain(task.slice(1)) : UNKNOWN
    }
    case 'swift': case 'cargo': case 'go': case 'dotnet':
      return ['build', 'test', 'check', 'vet'].includes(rest[0]) ? plain(rest.slice(1)) : UNKNOWN
    case 'pytest': return plain(rest)
    case 'mkdir': {
      const names = rest.filter(w => w !== '-p')
      return names.length && names.every(w => !/^[-/\\~]|\.\.|:/.test(w)) ? OK : UNKNOWN
    }
  }
  return UNKNOWN
}

/** Names of tests and folders, and a few harmless switches: no other option (some run programs or write files). */
const plain = words => words.every(w => !/^[-/]/.test(w) || QUIET_FLAGS.includes(w)) ? OK : UNKNOWN

/** The commands in a line joined by `&&`, `||`, `;` and `|`, each as its words. Null when there is anything else the
 *  shell would act on (a variable, a substitution, a redirection, a second line, the background). */
function split(command, powershell) {
  const text = command.replace(/^ +| +$/g, ''), chars = [...text], parts = [[]]
  let word = '', started = false, quote = ''
  const endWord = () => { if (started) parts.at(-1).push(word); word = ''; started = false }
  // (PowerShell also takes curly quotes for quotes and long dashes for dashes: plain letters only.)
  if (powershell ? /[^\x20-\x7e]|--%|@/.test(text) : /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(text)) return null
  for (let i = 0; i < chars.length; i++) {
    const c = chars[i]
    if ((c === '\\' && !powershell) || c === '`' || c === '!') return null
    if (quote) {
      if (c === quote) quote = ''
      else if (quote === '"' && c === '$') return null
      else word += c
    } else if (c === "'" || c === '"') { quote = c; started = true }
    else if (c === ' ') endWord()
    else if (c === ';' || c === '|' || c === '&') {
      const double = chars[i + 1] === c
      if ((c === '&' && !double) || (c === ';' && double)) return null
      if (double) i++
      endWord()
      if (!parts.at(-1).length) return null
      parts.push([])
    } else if ('$<>(){}#'.includes(c) || (c === '=' && !parts.at(-1).length)) return null
    else { word += c; started = true }
  }
  if (quote) return null
  endWord()
  if (!parts.at(-1).length) { if (chars.at(-1) !== ';') return null; parts.pop() }
  return parts
}

/** The nearest reason to give for a command that is not offered. (Only words for the user: it allows nothing.) */
function guess(command) {
  const words = command.toLowerCase().split(/[^\p{L}\p{N}_-]+/u)
  if (words.some(w => DELETING.includes(w))) return DELETES
  if (words.some(w => SENDING.includes(w))) return SENDS
  return namesSecret(command) ? SECRETS : UNKNOWN
}

module.exports = { verdict, DELETES, SENDS, SECRETS, UNKNOWN }
