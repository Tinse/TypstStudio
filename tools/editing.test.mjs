import assert from 'node:assert/strict'
import { test } from 'node:test'
import { loadModels } from './models.mjs'

const { EditorSession } = await loadModels()('EditorSession')

function open(text) {
  const changes = []
  const view = []
  const model = new EditorSession(text, () => changes.push(model.text))
  const port = model.port
  port.select = (start, end) => { port.start = start; port.end = end }
  port.replace = next => view.push(next)
  return { model, port, changes, view }
}

test('wrapping a selection keeps UTF-16 offsets and can be undone and redone', () => {
  const { model, port, changes, view } = open('中🙂文')
  port.select(1, 3)
  model.insert('$ ', ' $')
  assert.equal(model.text, '中$ 🙂 $文')
  assert.deepEqual([port.start, port.end], [3, 5])
  model.undo(false)
  assert.equal(model.text, '中🙂文')
  assert.equal(port.start, 1)
  model.undo(true)
  assert.equal(model.text, '中$ 🙂 $文')
  assert.deepEqual(view, changes)
})

test('find wraps, replaces only a selected match, supports deletion and allows undo', () => {
  const { model, port, changes } = open('a 🙂 a')
  assert.equal(model.find('a', 'other'), true)
  assert.equal(model.text, 'a 🙂 a')
  assert.deepEqual([port.start, port.end], [0, 1])
  assert.equal(model.find('a'), true)
  assert.deepEqual([port.start, port.end], [5, 6])
  assert.equal(model.find('a', ''), true)
  assert.equal(model.text, 'a 🙂 ')
  assert.deepEqual([port.start, port.end], [0, 1])
  assert.equal(model.find('a', '中'), false)
  assert.equal(model.text, '中 🙂 ')
  model.undo(false)
  assert.equal(model.text, 'a 🙂 ')
  assert.equal(changes.length, 3)
})

test('input callbacks never echo the same text back to the native editor', () => {
  const { model, changes, view } = open('before')
  model.edit('after')
  model.edit('after')
  assert.deepEqual(changes, ['after'])
  assert.deepEqual(view, [])
  model.undo(false)
  assert.deepEqual(view, ['before'])
})
