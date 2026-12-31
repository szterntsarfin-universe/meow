'use strict'
// What may be allowed from a card, and how the cats follow what Claude Code tells. No window: node test/rules.js
const fs = require('node:fs'), os = require('node:os'), path = require('node:path')
const { verdict, DELETES, SENDS, SECRETS, UNKNOWN } = require('../app/rules')
const { Store } = require('../app/store')
const { Bridge, connect, disconnect, standing } = require('../bridge')
const { linkOf, pidOf, appFolders } = require('../app/reach')
const Words = require('../app/words')
let failures = 0, count = 0
const check = (name, ok, more = '') => { count++; if (!ok) { failures++; console.log(`FAIL  ${name}  ${more}`) } }
const word = v => ({ [DELETES]: 'deletes', [SENDS]: 'sends', [SECRETS]: 'secrets', [UNKNOWN]: 'unknown' })[v] || 'ok'

const commands = {
  Bash: { ok: ['ls -la', 'git status', 'npm test', 'npm run build && git diff', 'cat a.txt | grep "x y"', 'mkdir -p a/b', 'dotnet test', 'pwd;'],
    deletes: ['rm -rf old', 'npm test && rm x', 'git reset --hard', 'mv a b'], sends: ['curl example.com', 'git push', 'gh pr create'],
    secrets: ['cat .env', 'cat ~/.ssh/id_rsa', 'echo $SECRET_TOKEN'],
    unknown: ['node x.js', 'ls $(x)', 'echo a > b', 'ls `x`', 'ls\nx', 'a=1 ls', 'git log --output=x', 'npm test -- --config=x', 'cat C:\\x', 'ls & x', 'cat //server/share/x', 'mkdir C:/x', 'npm install x', 'echo a\u202eb', ''] },
  PowerShell: { ok: ['Get-ChildItem', 'dir C:\\Users\\me\\app', 'Get-Content .\\a.txt', "Select-String 'x' a.txt", 'npm test', 'git status; git diff', 'GCI | Sort-Object Name'],
    deletes: ['Remove-Item old -Recurse', 'del x', 'ri x', 'echo a | Set-Content b', 'format c:'], sends: ['iwr example.com', 'Invoke-RestMethod x', 'git push'],
    secrets: ['Get-Content .env', 'gc C:\\Users\\me\\.ssh\\id_rsa'],
    unknown: ['Get-ChildItem Env:', 'dir HKCU:\\Software', 'Get-Content \\\\server\\share\\x', 'dir FileSystem::C:\\x', 'Get-Content (x)', 'iex x', '& x', 'echo \u2018a\u2019; x', 'echo \u201ca\u201d', 'echo --% a', 'echo @a', 'ls | % { x }', 'npm test > x', 'head a', 'Get-Content a.txt:hidden', 'sort-object { x }'] }
}
for (const [tool, sets] of Object.entries(commands)) for (const [wanted, list] of Object.entries(sets)) for (const command of list) {
  const got = word(verdict(tool, { command }, '/x'))
  check(`${tool}: ${JSON.stringify(command)}`, wanted === 'ok' ? got === 'ok' : got === wanted, `${got}, not ${wanted}`)
}
check('no sandbox: not from here', word(verdict('Bash', { command: 'ls', dangerouslyDisableSandbox: true })) === 'unknown')

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'meow rules ')), cwd = path.join(root, 'app'), out = path.join(root, 'out')
for (const f of [cwd, out, path.join(cwd, 'src'), path.join(cwd, '.git')]) fs.mkdirSync(f)
fs.writeFileSync(path.join(cwd, 'a.txt'), 'x')
try { fs.symlinkSync(out, path.join(cwd, 'link'), 'junction') } catch {}
const files = [['Write', 'new.txt', 'ok'], ['Write', path.join(cwd, 'src', 'deep', 'n.txt'), 'ok'], ['Edit', 'a.txt', 'ok'], ['Write', 'a.txt', 'deletes'], ['Edit', '../b.txt', 'unknown'], ['Edit', '.git/config', 'unknown'],
  ['Write', 'src/.claude/settings.json', 'unknown'], ['Write', 'link/x.txt', 'unknown'], ['Edit', 'GIT~1/config', 'unknown'], ['Write', 'a.txt:b', 'unknown'], ['Write', 'src./x', 'unknown'], ['Edit', '//server/x', 'unknown'], ['Edit', '\\\\server\\x', 'unknown'], ['Edit', cwd, 'unknown']]
for (const [tool, file, wanted] of files) { const got = word(verdict(tool, { file_path: file }, cwd)); check(`${tool} ${file}`, got === wanted, `${got}, not ${wanted}`) }
check('a change with no folder known', word(verdict('Edit', { file_path: 'a' }, '')) === 'unknown')
check('Read', word(verdict('Read', { file_path: '/x/a.txt' })) === 'ok' && word(verdict('Read', { file_path: '/x/.env' })) === 'secrets' && word(verdict('Read', { file_path: '\\\\server\\x' })) === 'unknown')
check('other tools', word(verdict('mcp__mail__send_message', {})) === 'sends' && word(verdict('mcp__x__delete', {})) === 'deletes' && word(verdict('WebFetch', { url: 'x' })) === 'unknown')

// The list.
let time = 1e6
const store = new Store({ now: () => time })
const tell = (session_id, hook_event_name, more = {}, from = 'cli') => { time += 10; store.hear({ session_id, hook_event_name, cwd: 'C:\\Users\\me\\shop', ...more }, from) }
const answers = [], ask = (session_id, tool_name, tool_input, more = {}) => { const e = { session_id, hook_event_name: 'PermissionRequest', tool_name, tool_input, cwd, ...more }; store.hear(e, 'cli'); const took = store.take(e, d => answers.push(d), 'cli'); return took && store.asks.at(-1).id }
const see = id => store.state().sessions.find(s => s.id === id), order = () => store.state().sessions.map(s => s.id).join('')

tell('z', 'UserPromptSubmit', { prompt: 'x' }, 'sdk-cli')
check('a scripted run is not listed', !store.state().sessions.length)
tell('a', 'PreToolUse', { tool_name: 'Read' })
check('a session is named after its folder until its first message', see('a').title === 'shop' && see('a').place === 'Terminal')
tell('a', 'UserPromptSubmit', { prompt: '\nFix the login page\nmore' })
check('then after the message', see('a').title === 'Fix the login page' && see('a').mood === 'working')
for (const id of 'bcd') tell(id, 'UserPromptSubmit', { prompt: id })
tell('b', 'Stop', { last_assistant_message: 'All **done**.' })
check('finished: pink, on top, with its last message', order()[0] === 'b' && see('b').mood === 'ready' && see('b').card.text === 'All done.')
tell('c', 'StopFailure')
check('an error', see('c').mood === 'error' && see('c').line === 'Hit an error')
tell('d', 'Stop', { last_assistant_message: 'Two ways.\n\n**Which one?**' })
check('a turn that ends with a question waits', see('d').mood === 'asks' && see('d').card.kind === 'elsewhere' && see('d').card.text === 'Which one?' && order()[0] === 'd')
check('how many wait', store.state().waiting === 3)
const before = order()
store.look('b')
check('looked at: gray, in its place while its card is open', see('b').mood === 'seen' && order() === before)
store.letGo()
check('and then to the end', order().at(-1) === 'b' && store.state().waiting === 2)

let id = ask('a', 'Bash', { command: 'npm test', description: 'Run the tests' })
check('an ask: on top, with the exact call', order()[0] === 'a' && see('a').card.title === 'Run the tests' && see('a').card.detail === 'npm test' && see('a').line === 'Allow npm test?')
tell('a', 'PostToolUse', { tool_name: 'Read', tool_input: {}, agent_id: 'helper' })
check('a helper at work does not end it', see('a').mood === 'asks')
check('allow', store.answer(id, 'allow') && answers.pop().behavior === 'allow' && see('a').mood === 'working' && !store.answer(id, 'allow'))
id = ask('a', 'Bash', { command: 'rm -rf x' })
check('what may not be allowed here is not, whatever the window says', !store.answer(id, 'allow') && !answers.length && see('a').card.why === DELETES && !store.answer(id, 'answers', {}))
check('deny', store.answer(id, 'deny') && answers.pop().behavior === 'deny')
id = ask('a', 'Bash', { command: 'ls' }); const second = ask('a', 'Bash', { command: 'pwd' })
check('two at once: the older first', see('a').card.ask === id && see('a').card.more === 1)
store.answer(id, 'allow')
check('then the next', see('a').card.ask === second && see('a').mood === 'asks' && see('a').line === 'Allow pwd?')
answers.length = 0
tell('a', 'PostToolUse', { tool_name: 'Bash', tool_input: { command: 'pwd' } })
check('answered in Claude: the card goes', !store.asks.length && answers[0] === null && see('a').mood === 'working')
const questions = [{ question: 'Sort?', options: [{ label: 'A' }, { label: 'B' }] }, { question: 'Skip?', multiSelect: true, options: [{ label: 'C' }, { label: 'D' }] }]
id = ask('a', 'AskUserQuestion', { questions }); answers.length = 0
check('a question: not half answered, nor with something it did not offer', !store.answer(id, 'answers', { 'Sort?': ['A'] }) && !store.answer(id, 'answers', { 'Sort?': ['X'], 'Skip?': ['C'] }) && !store.answer(id, 'answers', { 'Sort?': ['A', 'B'], 'Skip?': ['C'] }) && !store.answer(id, 'allow'))
store.answer(id, 'answers', { 'Sort?': ['A'], 'Skip?': ['D', 'C'] })
check('answered whole', answers[0].updatedInput.answers['Sort?'] === 'A' && answers[0].updatedInput.answers['Skip?'] === 'C, D' && answers[0].updatedInput.questions === questions)
check('a plan is left to Claude', ask('a', 'ExitPlanMode', {}) === false && see('a').mood === 'asks')
tell('a', 'SessionEnd')
check('closed: it leaves', !see('a'))

// Going to a session.
tell('g', 'UserPromptSubmit', { prompt: 'g' }); tell('g', 'Stop', { last_assistant_message: 'Which?' })
store.visit('g')
check('a question at the end of a turn was seen there', see('g').mood === 'seen' && see('g').card.text === 'Which?')
id = ask('g', 'Bash', { command: 'ls' }); store.visit('g')
check('a permission still waits after a visit', see('g').mood === 'asks' && store.asks.length === 1)
answers.length = 0; store.clear()
check('disconnected: the list is empty, and Claude asks itself', !store.state().sessions.length && !store.asks.length && answers[0] === null)

const env = { APPDATA: path.join(root, 'Roaming'), LOCALAPPDATA: path.join(root, 'Local') }
const save = (record, ...at) => { const f = path.join(root, ...at); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, typeof record === 'string' ? record : JSON.stringify(record)) }
save({ sessionId: 'local_11-aa', cliSessionId: 'one' }, 'Roaming', 'Claude', 'claude-code-sessions', 'a', 'o', 'local_11-aa.json')
save({ sessionId: 'local_22-bb', cliSessionId: 'two' }, 'Local', 'Packages', 'Claude_x', 'LocalCache', 'Roaming', 'Claude', 'claude-code-sessions', 'a', 'o', 'local_22-bb.json')
save({ sessionId: 'local_3&x=y', cliSessionId: 'bad' }, 'Roaming', 'Claude', 'claude-code-sessions', 'a', 'o', 'local_3.json')
save('{', 'Roaming', 'Claude', 'claude-code-sessions', 'a', 'o', 'local_4.json')
save({ sessionId: 'one', pid: 77 }, 'config', 'sessions', '77.json')
check('the Claude app\u2019s own link, however it was installed', linkOf('one', appFolders(env)) === 'claude://code/continue?session=local_11-aa' && linkOf('two', appFolders(env)).endsWith('local_22-bb'))
check('no link from a strange record', linkOf('bad', appFolders(env)) === '' && linkOf('none', appFolders(env)) === '')
check('the program of a session', pidOf('one', path.join(root, 'config')) === 77 && pidOf('two', path.join(root, 'config')) === 0)

// Claude Code's settings.
const conf = path.join(root, 'conf'), settings = path.join(conf, 'settings.json'), mine = { port: 5000, secret: 'a' }
const theirs = JSON.stringify({ model: 'x', hooks: { Stop: [{ hooks: [{ type: 'command', command: 'say hi' }] }] } })
check('no settings yet', standing(mine, conf) === 'none')
save(theirs, 'conf', 'settings.json')
check('someone else\u2019s lines are not Meow\u2019s', standing(mine, conf) === 'none')
connect(mine, conf)
check('connected, for this port and secret only', standing(mine, conf) === 'connected' && standing({ ...mine, port: 5001 }, conf) === 'old' && standing({ ...mine, port: 50 }, conf) === 'old' && standing({ ...mine, secret: 'b' }, conf) === 'old')
connect({ ...mine, port: 5001 }, conf); disconnect(conf)
check('disconnected: as it was before', JSON.stringify(JSON.parse(fs.readFileSync(settings, 'utf8'))) === theirs && standing(mine, conf) === 'none')

const ids = now => Words.menu({ waiting: 0, hidden: false, connected: true, atStart: false, version: '1', ...now }).filter(Boolean).map(r => r.id).join()
check('the paw\u2019s menu', ids({}) === 'count,hide,atStart,disconnect,version,quit' && ids({ hidden: true, connected: false }) === 'count,show,atStart,connect,version,quit')

// The connection.
;(async () => {
  let held; const bridge = await new Bridge({ port: 0, secret: 's', onAsk: (_, answer) => { held = answer }, onGone: () => { held = 'gone' } }).start()
  const stopped = new AbortController(), url = `http://127.0.0.1:${bridge.port}/ask`, headers = { 'X-Meow': 's' }, body = JSON.stringify({ hook_event_name: 'PermissionRequest' })
  const sent = fetch(url, { method: 'POST', headers, body, signal: stopped.signal }).catch(() => {})
  await new Promise(done => setTimeout(done, 200)); stopped.abort(); await sent; await new Promise(done => setTimeout(done, 200))
  check('a Claude that was stopped takes its ask along', held === 'gone')
  check('a broken message is refused', (await fetch(url, { method: 'POST', headers, body: '{' })).status === 400)
  await bridge.stop()
  fs.rmSync(root, { recursive: true, force: true })
  console.log(`${count - failures} of ${count} rules passed`)
  process.exit(failures ? 1 : 0)
})()
