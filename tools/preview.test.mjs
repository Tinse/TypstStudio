import assert from 'node:assert/strict'
import { test } from 'node:test'
import { loadModels } from './models.mjs'

const { PreviewQueue } = await loadModels()('PreviewQueue')

test('rapid edits debounce and cancellation invalidates the current ticket', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] })
  const calls = []
  const queue = new PreviewQueue(async id => { calls.push(id) })
  queue.schedule(250)
  t.mock.timers.tick(249)
  queue.schedule(250)
  t.mock.timers.tick(249)
  assert.equal(queue.hasWork(), true)
  assert.deepEqual(calls, [])
  t.mock.timers.tick(1)
  await Promise.resolve()
  assert.deepEqual(calls, [queue.current()])
  assert.equal(queue.hasWork(), false)
  queue.schedule(30)
  const old = queue.current()
  queue.cancel()
  t.mock.timers.tick(50)
  assert.notEqual(old, queue.current())
  assert.equal(queue.hasWork(), false)
  assert.equal(calls.length, 1)
})

test('a slow render never overlaps another and the newest eligible request wins', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] })
  const gates = []
  const tickets = []
  const queue = new PreviewQueue(id => {
    tickets.push(id)
    return new Promise(resolve => gates.push(resolve))
  })
  for (let i = 0; i < 4; i++) {
    queue.schedule(1)
    t.mock.timers.tick(1)
  }
  assert.deepEqual(tickets, [1])
  gates.shift()()
  await Promise.resolve()
  assert.deepEqual(tickets, [1, 4])
  queue.schedule(5)
  t.mock.timers.tick(5)
  queue.cancel()
  gates.shift()()
  await Promise.resolve()
  assert.deepEqual(tickets, [1, 4])
  assert.equal(queue.hasWork(), false)
})

test('a newer delayed request supersedes an already queued render without skipping debounce', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] })
  const gate = Promise.withResolvers()
  const tickets = []
  const queue = new PreviewQueue(id => {
    tickets.push(id)
    return gate.promise
  })
  queue.schedule(1)
  t.mock.timers.tick(1)
  queue.schedule(1)
  t.mock.timers.tick(1)
  queue.schedule(650)
  gate.resolve()
  await Promise.resolve()
  t.mock.timers.tick(649)
  assert.deepEqual(tickets, [1])
  t.mock.timers.tick(1)
  await Promise.resolve()
  assert.deepEqual(tickets, [1, 3])
  assert.equal(queue.hasWork(), false)
})

test('a rejected render cannot strand a newer preview', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] })
  const warning = t.mock.method(console, 'warn', () => {})
  const gate = Promise.withResolvers()
  const tickets = []
  const queue = new PreviewQueue(id => {
    tickets.push(id)
    return id === 1 ? gate.promise : Promise.resolve()
  })
  for (let i = 0; i < 2; i++) {
    queue.schedule(1)
    t.mock.timers.tick(1)
  }
  gate.reject(new Error('window closed'))
  await Promise.resolve()
  await Promise.resolve()
  assert.equal(warning.mock.callCount(), 1)
  assert.deepEqual(tickets, [1, 2])
  assert.equal(queue.hasWork(), false)
})
