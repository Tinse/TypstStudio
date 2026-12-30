import assert from 'node:assert/strict'
import { test } from 'node:test'
import { loadModels } from './models.mjs'

const { History } = await loadModels()('History')

test('consecutive typing is one undo step, followed by an independent snippet', () => {
  const h = new History()
  h.remember('', 'a', 0, false)
  h.remember('a', 'ab', 1, false)
  h.remember('ab', 'ab[]', 2, true)
  assert.equal(h.move(false, 'ab[]', 3).text, 'ab')
  assert.equal(h.move(false, 'ab', 2).text, '')
  assert.equal(h.canUndo(), false)
  assert.equal(h.move(true, '', 0).text, 'ab')
  assert.equal(h.move(true, 'ab', 2).caret, 3)
  assert.equal(h.canRedo(), false)
})

test('a new edit invalidates redo and preserves UTF-16 caret positions', () => {
  const h = new History()
  h.remember('中🙂', '中🙂x', 3, true)
  const before = h.move(false, '中🙂x', 4)
  assert.equal(before.caret, 3)
  assert.equal(before.text, '中🙂')
  h.remember('中🙂', '中🙂a', 3, false)
  assert.equal(h.canRedo(), false)
})

test('the count and retained UTF-16 payload of both stacks have limits', () => {
  const h = new History()
  for (let i = 0; i < 120; ++i) h.remember(String(i), String(i + 1), 0, true)
  let undone = 0
  while (h.move(false, String(120 - undone), 0)) ++undone
  assert.equal(undone, 80)
  const large = 'a'.repeat(2 * 1024 * 1024)
  for (let n = 0; n < 5; ++n) h.remember(large, large + n, 0, true)
  assert.equal(h.move(false, large + 'x', 0).text, large)
  assert.equal(h.canRedo(), false)
  assert.equal(h.move(false, large, 0).text, large)
  assert.equal(h.canUndo(), false)
})

test('repeated undo, redo and a new branch do not leak the shared history budget', () => {
  const h = new History()
  const size = 1024 * 1024
  const text = 'a'.repeat(size)
  for (let i = 0; i < 4; ++i) h.remember(text, text, i, true)
  for (let i = 0; i < 20; ++i) {
    assert.equal(h.move(false, text, 4).caret, 3)
    assert.equal(h.move(true, text, 3).caret, 4)
  }
  h.move(false, text, 4)
  h.remember(text, 'new', 8, true)
  assert.equal(h.canRedo(), false)
  assert.deepEqual([0, 1, 2, 3].map(() => h.move(false, text, 0).caret), [8, 2, 1, 0])
})

test('clock rollback starts an independent undo step', t => {
  let now = 10000
  t.mock.method(Date, 'now', () => now)
  const h = new History()
  h.remember('', 'a', 0, false)
  now -= 1000
  h.remember('a', 'ab', 1, false)
  assert.equal(h.move(false, 'ab', 2).text, 'a')
})

test('a coalesced edit returning to its starting text leaves no empty undo step', () => {
  const h = new History()
  h.remember('note', 'notes', 4, false)
  h.remember('notes', 'note', 5, false)
  assert.equal(h.canUndo(), false)
  h.remember('note', 'note!', 4, false)
  assert.equal(h.move(false, 'note!', 5).text, 'note')
})
