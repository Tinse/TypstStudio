import assert from 'node:assert/strict'
import { test } from 'node:test'
import { loadModels } from './models.mjs'

// Model only the SDK methods used by PageCache. LRUCache.values() and
// keys() return arrays ordered from least to most recently accessed.
class FakeLRU extends Map {
  constructor(capacity) {
    super()
    this.capacity = capacity
  }
  keys() { return Array.from(super.keys()) }
  values() { return Array.from(super.values()) }
  remove(key) { this.delete(key) }
  put(key, item) {
    this.delete(key)
    this.set(key, item)
    if (this.size > this.capacity) this.remove(this.keys()[0])
    return item
  }
  get(key) {
    if (this.has(key)) return this.put(key, super.get(key))
  }
}
const { PageCache } = await loadModels({
  '@kit.ArkTS': 'export const util = { LRUCache: ' + FakeLRU.toString() + ' }',
  '@kit.ImageKit': 'export const image = {}',
  './Typesetter': 'export const Report = {}'
})('PageCache')

function page(number, mib = 5, validity = null) {
  const pixels = {
    releases: 0,
    getPixelBytesNumber() { return mib * 1024 * 1024 },
    async release() { this.releases++ }
  }
  return { pixels, report: { page: number, validity }, decoded: false }
}

test('revision, width, timezone changes and both date boundaries invalidate stale pages', t => {
  t.mock.timers.enable({ apis: ['Date'], now: 5000 })
  const offset = t.mock.method(Date.prototype, 'getTimezoneOffset', () => 0)
  const cache = new PageCache()
  for (const change of [
    () => cache.prepare(2, 800),
    () => cache.prepare(1, 1200),
    () => { offset.mock.mockImplementation(() => 60); cache.prepare(1, 800) },
    () => { t.mock.timers.setTime(3999); cache.prepare(1, 800) },
    () => { t.mock.timers.setTime(6000); cache.prepare(1, 800) }
  ]) {
    offset.mock.mockImplementation(() => 0)
    t.mock.timers.setTime(4000)
    const first = page(1, 5, [4, 6])
    cache.prepare(1, 800)
    cache.put(first, 1)
    cache.prepare(1, 800)
    assert.equal(cache.get(1), first)
    change()
    assert.equal(cache.get(1), undefined)
    assert.equal(first.pixels.releases, 0)
  }
})

test('only an evicted decoded bitmap with a decoded successor is released', () => {
  for (const [oldReady, visibleReady] of [[false, true], [true, false], [true, true]]) {
    const cache = new PageCache()
    cache.prepare(1, 900)
    const first = page(1)
    const second = page(2)
    cache.put(first, 1)
    if (oldReady) cache.didDecode(1)
    cache.put(second, 1)
    if (visibleReady) cache.didDecode(2)
    cache.put(page(3), 2)
    assert.equal(cache.get(1), undefined)
    assert.equal(first.pixels.releases, Number(oldReady && visibleReady))
    assert.equal(second.pixels.releases, 0)
    assert.equal(cache.get(2), second)
  }
})

test('16 MiB limit protects visible images and clearing discards late results', () => {
  const cache = new PageCache()
  cache.prepare(1, 1920)
  const first = page(1, 8)
  cache.put(first, 1)
  cache.didDecode(1)
  cache.put(page(2, 8), 1)
  assert.equal(cache.get(1), first)
  cache.didDecode(1)
  cache.put(page(3, 10), 1)
  assert.equal(cache.get(1), undefined)
  assert.equal(first.pixels.releases, 0)
  assert.equal(cache.get(3).report.page, 3)
  cache.clear()
  cache.put(page(4), 3)
  assert.equal(cache.get(3), undefined)
  assert.equal(cache.get(4), undefined)
})
