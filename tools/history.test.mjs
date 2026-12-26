import assert from 'node:assert/strict'
import { copyFile, mkdir } from 'node:fs/promises'
import { test } from 'node:test'

// Use DevEco's bundled Node 24 type stripping on a copy of this pure ArkTS
// model. The editor and its native I/O are tested using the emulator.
const temp = new URL('../.local/tests/', import.meta.url)
await mkdir(temp, {recursive: true})
const file = new URL('History.mts', temp)
await copyFile(new URL('../entry/src/main/ets/model/History.ets', import.meta.url), file)
const { History } = await import(file.href)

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
