'use strict'
// A stand-in for the model, on this computer: it always asks to run one harmless command, then says it is done.
const http = require('node:http')

const COMMAND = `node -e "require('fs').writeFileSync('ran.txt','yes')"`
const model = (command = COMMAND) => http.createServer((req, res) => {
  let text = ''
  req.on('data', part => { text += part })
  req.on('end', () => {
    let ask = {}
    try { ask = JSON.parse(text) } catch {}
    if (!req.url.startsWith('/v1/messages')) { res.writeHead(404, { 'Content-Type': 'application/json' }).end('{}'); return }
    if (req.url.includes('count_tokens')) { res.writeHead(200, { 'Content-Type': 'application/json' }).end('{"input_tokens":10}'); return }
    const shell = ['Bash', 'PowerShell'].find(name => (ask.tools || []).some(t => t.name === name))
    const answered = JSON.stringify(ask.messages || []).includes('"tool_result"')
    const block = shell && !answered
      ? { type: 'tool_use', id: 'toolu_meow1', name: shell, input: { command, description: 'Write a small test file' } }
      : { type: 'text', text: 'Done.' }
    const stop = block.type === 'tool_use' ? 'tool_use' : 'end_turn'
    const message = { id: 'msg_meow', type: 'message', role: 'assistant', model: ask.model, content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 10, output_tokens: 5 } }
    if (!ask.stream) { res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({ ...message, content: [block], stop_reason: stop })); return }
    res.writeHead(200, { 'Content-Type': 'text/event-stream' })
    const send = (type, data) => res.write(`event: ${type}\ndata: ${JSON.stringify({ type, ...data })}\n\n`)
    send('message_start', { message })
    send('content_block_start', { index: 0, content_block: block.type === 'text' ? { type: 'text', text: '' } : { ...block, input: {} } })
    send('content_block_delta', { index: 0, delta: block.type === 'text' ? { type: 'text_delta', text: block.text } : { type: 'input_json_delta', partial_json: JSON.stringify(block.input) } })
    send('content_block_stop', { index: 0 })
    send('message_delta', { delta: { stop_reason: stop, stop_sequence: null }, usage: { output_tokens: 5 } })
    send('message_stop', {})
    res.end()
  })
})

module.exports = { model, COMMAND }
