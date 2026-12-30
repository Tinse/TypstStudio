import { loadModels } from './models.mjs'

// Measure bookkeeping alone. Reuse the strings and supply a controlled
// 1 ms interval so host scheduling never creates a new undo group.
const { History } = await loadModels()('History')
const samples = Array.from({ length: 257 }, (_, n) => 'a'.repeat(n))
const scores = []
const wallClock = Date.now
let now = 10000
try {
  Date.now = () => ++now
  for (let round = 0; round < 17; round++) {
    const history = new History()
    for (let i = 0; i < 79; i++) history.remember(samples[i], samples[i + 1], i, true)
    const start = performance.now()
    for (let i = 0; i < 100000; i++) {
      const j = i % 256
      history.remember(samples[j], samples[j + 1], j, false)
    }
    const elapsed = performance.now() - start
    if (!history.canUndo() || history.canRedo()) throw Error('Unexpected history state')
    if (round >= 4) scores.push(elapsed)
  }
} finally {
  Date.now = wallClock
}
scores.sort((a, b) => a - b)
console.log('History.remember × 100,000 on Node', process.version, 'median', scores[6].toFixed(3), 'ms')
