import assert from 'node:assert/strict'
import { beforeEach, afterEach, test } from 'node:test'
import { loadModels } from './models.mjs'

// In-memory Core File Kit with short reads/writes and controllable failures.
// No platform method below can read or write a host path.
const files = new Map()
const handles = new Set()
const writes = []
const dir = '/private/files/drafts/'
let declaredSize, failSync, failRename, selection, readLimit, writeLimit, projectError

beforeEach(() => {
  files.clear()
  writes.length = 0
  declaredSize = selection = undefined
  failSync = failRename = projectError = false
  readLimit = writeLimit = Infinity
})
afterEach(() => assert.equal(handles.size, 0, 'every opened descriptor should close'))

globalThis.testKit = {
  fileIo: {
    OpenMode: { READ_ONLY: 0, READ_WRITE: 2, TRUNC: 8, CREATE: 4 },
    async open(path, mode) {
      if (!files.has(path) && !(mode & 4)) throw Error('missing ' + path)
      if (mode & 8) files.set(path, Buffer.alloc(0))
      const fd = { path, cursor: 0 }
      handles.add(fd)
      return { fd }
    },
    async stat(fd) {
      return { isFile: () => true, size: declaredSize ?? files.get(fd.path).length }
    },
    async read(fd, buffer, {length}) {
      const n = files.get(fd.path).copy(Buffer.from(buffer), 0, fd.cursor, fd.cursor + Math.min(length, readLimit))
      fd.cursor += n
      return n
    },
    async write(fd, bytes, {length}) {
      const n = Math.min(length, writeLimit)
      files.set(fd.path, Buffer.concat([files.get(fd.path), Buffer.from(bytes, 0, n)]))
      return n
    },
    async fsync() { if (failSync) throw Error('full') },
    async close(file) { assert.ok(handles.delete(file.fd)) },
    async access(path) { return files.has(path) },
    async unlink(path) { files.delete(path) },
    async rename(from, to) {
      if (failRename) throw Error('rename failed')
      writes.push([to, files.get(from).toString()])
      files.set(to, files.get(from))
      files.delete(from)
    },
    async readText(path) { return files.get(path).toString() }
  },
  fileUri: { FileUri: class { constructor(uri) { this.name = decodeURIComponent(uri.split('/').at(-1)) } } },
  picker: {
    DocumentSelectOptions: class {},
    DocumentSaveOptions: class {},
    DocumentViewPicker: class {
      async select() { return selection ? [selection] : [] }
      async save() { return selection ? [selection] : [] }
    }
  },
  async layout(...args) {
    assert.match(args.at(-1), /^\/private\/files\/drafts\/\d+z\.zip$/)
    return { report: { error: projectError ? { message: 'bad zip' } : null },
      data: new TextEncoder().encode('= Hello').buffer }
  }
}
const load = loadModels({
  '@kit.CoreFileKit': 'export const {fileIo, fileUri, picker} = globalThis.testKit',
  '@kit.ArkTS': 'export const util = {TextDecoder: {create: (...a) => ({decodeToString: b => new TextDecoder(...a).decode(b)})}, ' +
    'TextEncoder: {create: () => ({encodeInto: s => new TextEncoder().encode(s)})}}',
  '@kit.AbilityKit': 'export const common = {}',
  './Typesetter': 'export const Operation = {OpenProject: 7}, layout = globalThis.testKit.layout'
})
const { Draft, fileName } = await load('Draft')
const { offeredName, readImport } = await load('FileAccess')
const { Documents } = await load('Documents')
const library = () => new Documents({ filesDir: '/private/files' })

test('draft keys stay local and existing project names preserve their ID', () => {
  assert.equal(new Draft('912z--lab--A.typ').label, 'lab--A.zip')
  assert.equal(library().projectPath(new Draft('912z--lab--A.typ')), dir + '912z.zip')
  assert.equal(library().projectPath(new Draft('123--A.typ')), '')
  for (const key of ['../bad.typ', '1--../bad.typ', 'archive--1--A.typ', '1--a\\b.typ', '1--x\0.typ', '.last']) {
    assert.throws(() => new Draft(key))
  }
  assert.equal(fileName(' .typ '), '未命名.typ')
  assert.equal(fileName('A\u202e\\B?.typ'), 'A__B_.typ')
  assert.equal(fileName('A'.repeat(63) + '🙂'), 'A'.repeat(63) + '.typ')
})

test('a FileOpen offer requires an external authority and clean decoded path segments', async () => {
  assert.equal(offeredName('file://docs/Download/%E7%AC%94%E8%AE%B0.typ'), '笔记.typ')
  for (const uri of [
    'https://docs/user/notes.typ', 'file:///private/notes.typ', 'file://com.tinse.typststudio/a.typ',
    'file://COM.Tinse.TypstStudio/a.typ', 'file://docs/%2e%2e/n.typ', 'file://docs/n%2Fname.typ',
    'file://docs/n%5Cname.typ', 'file://docs/na%00me.typ', 'file://docs/%E2%80%AEa.typ',
    'file://docs/n.zip?x=.typ', 'file://docs/%.typ', 'file://docs/n.typ#frag', 'file://docs/n.zip'
  ]) {
    assert.equal(offeredName(uri), '', uri)
    await assert.rejects(library().importTyp(uri), /文件管理器/)
  }
})

test('short reads, an empty file, UTF-8 BOM and invalid input are handled without truncation', async () => {
  readLimit = 2
  files.set('notes', Buffer.from('\uFEFF笔记🙂'))
  assert.equal(await readImport('notes'), '笔记🙂')
  files.set('notes', Buffer.alloc(0))
  assert.equal(await readImport('notes'), '')
  files.set('notes', Buffer.from([255]))
  await assert.rejects(readImport('notes'), /UTF-8/)
  for (const size of [2, 0, -1, 2097153, NaN]) {
    declaredSize = size
    await assert.rejects(readImport('notes'), /2 MiB|不完整|发生变化/)
  }
})

test('project imports stream exact chunks and discard oversize, changed and invalid files', async () => {
  const docs = library()
  assert.equal(await docs.importProject(), undefined)
  selection = 'file://docs/project.zip'
  const data = Buffer.alloc(256 * 1024 + 5, 37)
  files.set(selection, data)
  readLimit = 100003
  writeLimit = 49003
  for (const size of [0, 16 * 1024 * 1024 + 1, data.length - 1, data.length + 1]) {
    declaredSize = size
    await assert.rejects(docs.importProject(), /16 MiB|不完整|发生变化/)
    assert.equal(files.size, 1)
  }
  declaredSize = undefined
  projectError = true
  await assert.rejects(docs.importProject(), /bad zip/)
  assert.equal(files.size, 1)
  projectError = false
  const {draft, text} = await docs.importProject()
  assert.equal(text, '= Hello')
  assert.deepEqual(files.get(docs.projectPath(draft)), data)
  const renamed = await docs.rename(draft, 'new')
  assert.equal(renamed.label, 'new.zip')
  assert.equal(docs.projectPath(draft), docs.projectPath(renamed))
})

test('a UTF-8 character split at 256 KiB survives text import, saving and export', async () => {
  const docs = library()
  const input = 'file://docs/Download/%E7%AC%94%E8%AE%B0.txt'
  const text = 'a'.repeat(256 * 1024 - 1) + '🙂中文'
  files.set(input, Buffer.from(text))
  selection = input
  const opened = await docs.importTyp()
  assert.equal(opened.draft.label, '笔记.typ')
  assert.equal(opened.text, text)
  assert.equal(await docs.read(opened.draft), text)
  selection = 'file://docs/Download/copy.typ'
  files.set(selection, Buffer.from('stale'))
  writeLimit = 65536
  assert.equal(await docs.exportSource('copy.typ', opened.text), true)
  assert.deepEqual(files.get(selection), files.get(input))
})

test('cancelled or failed exports do not report success or expose the provider path', async () => {
  const docs = library()
  assert.equal(await docs.exportSource('copy.typ', 'new'), false)
  assert.equal(files.size, 0)
  selection = 'file://docs/Download/private.typ'
  await assert.rejects(docs.exportSource('copy.typ', 'new'), error => {
    assert.match(error.message, /文件写入失败/)
    assert.doesNotMatch(error.message, /private\.typ|file:\/\//)
    return true
  })
  files.set(selection, Buffer.alloc(0))
  failSync = true
  await assert.rejects(docs.exportSource('copy.typ', 'new'), /文件写入失败/)
})

test('two saves join only the identical tail and A to B to A stays ordered', async () => {
  const docs = library()
  const draft = new Draft('1--A.typ')
  writeLimit = 2
  const first = docs.save(draft, '笔记')
  assert.equal(docs.save(draft, '笔记'), first)
  await Promise.all([first, docs.save(draft, 'B'), docs.save(draft, '笔记')])
  assert.deepEqual(writes.map(([, text]) => text), ['笔记', 'B', '笔记'])
  assert.equal(await docs.read(draft), '笔记')
})

test('interrupted saves preserve the original, remove temp data and allow retry', async () => {
  const docs = library()
  const draft = await docs.create('A', 'last good')
  for (const reason of ['short', 'sync', 'rename']) {
    writeLimit = reason === 'short' ? 0 : 2
    failSync = reason === 'sync'
    failRename = reason === 'rename'
    const write = docs.save(draft, 'new')
    const same = docs.save(draft, 'new')
    await Promise.all([assert.rejects(write), assert.rejects(same)])
    assert.equal(await docs.read(draft), 'last good')
    assert.ok(!files.has(dir + draft.key + '.tmp'))
  }
  failRename = false
  await docs.save(draft, 'new')
  assert.equal(await docs.read(draft), 'new')
})

test('a repeated timestamp cannot overwrite an active or archived draft', async t => {
  t.mock.method(Date, 'now', () => 100)
  const docs = library()
  const a = await docs.create('title', 'old')
  await docs.archive(a, false)
  const b = await library().create('title', 'new')
  const c = await library().create('title', 'again')
  await docs.archive(a, true)
  for (const [draft, text] of [[a, 'old'], [b, 'new'], [c, 'again']]) {
    assert.equal(await docs.read(draft), text)
  }
})
