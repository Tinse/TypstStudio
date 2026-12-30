import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import { posix } from 'node:path'
import { test } from 'node:test'

const read = file => readFileSync(new URL('../' + file, import.meta.url), 'utf8')
const files = dir => readdirSync(new URL('../' + dir, import.meta.url), {recursive: true})
  .map(path => path.replaceAll('\\', '/'))

function checkGraph(edges) {
  const visited = new Set()
  function visit(name, path) {
    if (visited.has(name)) return
    assert.ok(edges.has(name), 'Unresolved module: ' + name)
    assert.ok(!path.includes(name), 'Dependency cycle: ' + [...path, name].join(' -> '))
    for (const child of edges.get(name)) visit(child, [...path, name])
    visited.add(name)
  }
  assert.ok(edges.size > 0)
  for (const name of edges.keys()) visit(name, [])
}

test('ArkTS static relative imports are acyclic', () => {
  const root = 'entry/src/main/ets/'
  const edges = new Map()
  for (const file of files(root).filter(f => f.endsWith('.ets'))) {
    const imports = read(root + file).matchAll(/(?:\bfrom|\bimport)\s*['"](\.[^'"]+)['"]/g)
    const paths = [...imports].map(([, spec]) => posix.join(posix.dirname(file), spec.replace(/\.ets$/, '') + '.ets'))
    edges.set(file, paths)
  }
  checkGraph(edges)
})

test('Rust production modules have no cyclic crate::module references', () => {
  // The engine uses top-level files and absolute crate:: paths. Do not
  // treat test modules or the crate root that wires them together as peers.
  const root = 'engine/src/'
  const edges = new Map()
  for (const file of files(root).filter(f => f.endsWith('.rs') && !/^(lib|.*tests)\.rs$/.test(f))) {
    const src = read(root + file).replace(/\/\/[^\n]*/g, '')
    const names = [...src.matchAll(/\bcrate::(\w+)::/g)].map(([, name]) => name)
    for (const [, list] of src.matchAll(/\buse\s+crate::\{([^;]+)\};/g)) {
      for (const [, name] of list.matchAll(/\b(\w+)::/g)) names.push(name)
    }
    edges.set(file.slice(0, -3), names)
  }
  checkGraph(edges)
})

test('ArkTS operation codes match every native dispatch code', () => {
  const src = read('entry/src/main/ets/model/Typesetter.ets')
  const ops = src.match(/enum Operation\s*\{([^}]+)\}/)[1].split(',').map(s => s.trim()).filter(Boolean)
  const rust = read('engine/src/lib.rs').match(/mod action\s*\{([^}]+)\}/)[1]
  const codes = [...rust.matchAll(/pub const (\w+): u32 = (\d+);/g)]
  assert.deepEqual(codes.map(([, name, n]) => [name.replaceAll('_', ''), Number(n)]),
    ops.map((name, n) => [name.toUpperCase(), n]))
})
