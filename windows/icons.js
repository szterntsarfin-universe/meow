'use strict'
// Draws the paw's icons: node icons.js. The paw by the clock and the app's icon are the same picture in every size.
const fs = require('node:fs'), path = require('node:path'), zlib = require('node:zlib')
const PAW = [[0, 2, 2, 3], [3, 0, 2, 3], [7, 0, 2, 3], [10, 2, 2, 3], [4, 4, 4, 1], [3, 5, 6, 1], [2, 6, 8, 3], [3, 9, 2, 1], [7, 9, 2, 1]]

const crc = data => { let c = ~0; for (const b of data) { c ^= b; for (let k = 0; k < 8; k++) c = c & 1 ? (c >>> 1) ^ 0xEDB88320 : c >>> 1 } return ~c >>> 0 }
function chunk(name, data) {
  const body = Buffer.concat([Buffer.from(name), data]), out = Buffer.alloc(body.length + 8)
  out.writeUInt32BE(data.length, 0); body.copy(out, 4); out.writeUInt32BE(crc(body), body.length + 4)
  return out
}

/** A dark tile with round corners and the pink paw, whole pixels only. */
function png(size) {
  const scale = Math.max(1, Math.floor(size * 0.82 / 12)), left = Math.floor((size - 12 * scale) / 2), top = Math.floor((size - 10 * scale) / 2), round = size * 0.2
  const rows = []
  for (let y = 0; y < size; y++) {
    const row = Buffer.alloc(1 + size * 4)
    for (let x = 0; x < size; x++) {
      const dx = Math.max(round - x - 0.5, x + 0.5 - (size - round), 0), dy = Math.max(round - y - 0.5, y + 0.5 - (size - round), 0)
      const alpha = Math.max(0, Math.min(1, round - Math.hypot(dx, dy) + 0.5)), px = Math.floor((x - left) / scale), py = Math.floor((y - top) / scale)
      const pink = PAW.some(([a, b, w, h]) => px >= a && px < a + w && py >= b && py < b + h)
      row.set([...(pink ? [0xFF, 0x93, 0xAE] : [0x17, 0x14, 0x1F]), Math.round(alpha * 255)], 1 + x * 4)
    }
    rows.push(row)
  }
  const head = Buffer.alloc(13); head.writeUInt32BE(size, 0); head.writeUInt32BE(size, 4); head.set([8, 6, 0, 0, 0], 8)
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', head), chunk('IDAT', zlib.deflateSync(Buffer.concat(rows))), chunk('IEND', Buffer.alloc(0))])
}

function ico(sizes) {
  const pictures = sizes.map(png), head = Buffer.alloc(6 + 16 * sizes.length)
  head.writeUInt16LE(1, 2); head.writeUInt16LE(sizes.length, 4)
  let at = head.length
  sizes.forEach((size, i) => {
    const o = 6 + 16 * i
    head.set([size % 256, size % 256, 0, 0, 1, 0, 32, 0], o); head.writeUInt32LE(pictures[i].length, o + 8); head.writeUInt32LE(at, o + 12)
    at += pictures[i].length
  })
  return Buffer.concat([head, ...pictures])
}
fs.writeFileSync(path.join(__dirname, 'app', 'paw.ico'), ico([16, 20, 24, 32, 40, 48, 64, 128, 256]))
fs.writeFileSync(path.join(__dirname, 'app', 'paw.png'), png(16))
fs.writeFileSync(path.join(__dirname, 'app', 'paw@2x.png'), png(32))
