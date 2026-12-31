'use strict'
// The pixel cats, on a 16 by 16 grid (the same ones as on the Mac: Sources/Meow/Cat.swift).
const Cats = (() => {
  const NS = 'http://www.w3.org/2000/svg'
  const ROWS = ['................', '.#........#.....', '.##......##.....', '.###....###.....', '.##########.....', '.##########.....', '.##########.....',
    '.##########.....', '.##########.....', '.##########.....', '.##########..#..', '.##########.##..', '.############...', '..ddd..ddd......']
  const PAW = [[0, 2, 2, 3], [3, 0, 2, 3], [7, 0, 2, 3], [10, 2, 2, 3], [4, 4, 4, 1], [3, 5, 6, 1], [2, 6, 8, 3], [3, 9, 2, 1], [7, 9, 2, 1]]
  const INK = '#1A1423'
  const BADGES = { asks: ['#7656FA', 'M12.2 2.1a1.1 1.1 0 1 1 1.6 1c-.35.2-.5.35-.5.7M13.3 4.55v.05'], error: ['#D93636', 'M13.3 1.1v2M13.3 4.35v.05'], ready: ['#23874B', 'M11.9 2.8l1 1 1.9-2.2'] }
  const NAMES = { asks: 'Needs you', error: 'Hit an error', ready: 'Finished', working: 'Working', seen: 'Resting' }

  const make = (tag, attributes) => { const e = document.createElementNS(NS, tag); for (const [k, v] of Object.entries(attributes)) e.setAttribute(k, v); return e }
  const rect = (x, y, width, height, fill) => make('rect', { x, y, width, height, fill })
  function body(pink) {
    const g = make('g', {})
    ROWS.forEach((row, y) => { for (const m of row.matchAll(/#+|d+/g)) g.append(rect(m.index, y, m[0].length, 1, m[0][0] === 'd' ? (pink ? '#C95B7B' : '#625C70') : pink ? '#FF93AE' : '#928CA1')) })
    return g
  }

  function cat(mood) {
    const svg = make('svg', { viewBox: '0 0 16 16', class: `cat ${mood}`, role: 'img', 'aria-label': NAMES[mood], 'shape-rendering': 'crispEdges' })
    svg.append(body(['asks', 'error', 'ready'].includes(mood)))
    if (mood === 'working') { const pink = body(true); pink.setAttribute('class', 'fill'); svg.append(pink) }
    for (const eye of [3, 8]) {
      const spots = { asks: [[0, 6, 1, 2]], working: [[0, 6, 1, 2]], ready: [[-1, 7, 1, 1], [0, 6, 1, 1], [1, 7, 1, 1]], error: [[-1, 6, 1, 1], [1, 6, 1, 1], [0, 7, 1, 1], [-1, 8, 1, 1], [1, 8, 1, 1]], seen: [[-1, 7, 3, 1]] }[mood]
      for (const [x, y, w, h] of spots) svg.append(rect(eye + x, y, w, h, INK))
    }
    if (mood === 'working') svg.append(rect(2, 10, 8, 4, '#DCD7EE'), rect(5, 11, 2, 1, '#7656FA'))
    else svg.append(rect(5, mood === 'error' ? 10 : 9, 2, 1, INK))
    if (BADGES[mood]) {
      const [color, sign] = BADGES[mood]
      svg.append(make('rect', { x: 10.6, y: 0, width: 5.4, height: 5.4, rx: 0.8, fill: color }),
        make('path', { d: sign, fill: 'none', stroke: '#fff', 'stroke-width': 0.85, 'stroke-linecap': 'round', 'shape-rendering': 'geometricPrecision' }))
    }
    return svg
  }

  function paw() {
    const svg = make('svg', { viewBox: '0 0 12 10', class: 'paw', 'aria-hidden': 'true', 'shape-rendering': 'crispEdges' })
    for (const p of PAW) svg.append(rect(...p, '#FF93AE'))
    return svg
  }
  return { cat, paw }
})()
