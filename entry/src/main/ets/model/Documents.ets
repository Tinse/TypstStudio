import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { layout, Operation } from './Typesetter';

export class Draft {
  key: string;
  name: string;
  modified: number;
  project: boolean;
  label: string;
  constructor(key: string, modified: number = Date.now()) {
    this.key = key;
    this.name = key.substring(key.indexOf('--') + 2);
    this.modified = modified;
    this.project = /^\d+z--/.test(key);
    this.label = this.project ? this.name.replace(/\.typ$/i, '.zip') : this.name;
  }
}

export interface OpenedProject {
  draft: Draft;
  text: string;
}

export class Manuscript {
  name: string;
  text: string;
  constructor(name: string, text: string) {
    this.name = name;
    this.text = text;
  }
}

export function fileName(title: string): string {
  const name = title.trim().replace(/\.typ$/i, '').replace(/[\\/:*?"<>|\x00-\x1f]/g, '_')
    .slice(0, 64).replace(/[\uD800-\uDBFF]$/, '').trim();
  return (name || '未命名') + '.typ';
}

const ARCHIVE_PREFIX = 'archive--';
const MAX_IMPORT = 2 * 1024 * 1024;
const MAX_ZIP = 16 * 1024 * 1024;
const DRAFT_KEY = /^\d+z?--[^/\\]+\.typ$/;
const META_BATCH = 12;

// FileOpen can also arrive from a third-party app. Accept only an
// authority-based file URI and never use the name as a sandbox path.
export function offeredName(uri: string): string {
  if (uri.length > 4096 || !/^file:\/\/[A-Za-z0-9_.-]+\//.test(uri) ||
    uri.startsWith('file://com.tinse.typststudio/')) {
    return '';
  }
  try {
    const name = new fileUri.FileUri(uri).name;
    if (!/\.typ$/i.test(name) || /[\/\\\x00-\x1f\u202a-\u202e\u2066-\u2069]/.test(name)) {
      return '';
    }
    return name;
  } catch (e) {
    return '';
  }
}

async function writeAll(uri: string, bytes: ArrayBuffer, create: boolean): Promise<void> {
  const mode = fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC | (create ? fs.OpenMode.CREATE : 0);
  try {
    const file = await fs.open(uri, mode);
    try {
      let sent = 0;
      while (sent < bytes.byteLength) {
        const n = await fs.write(file.fd, sent === 0 ? bytes : bytes.slice(sent));
        if (n <= 0) {
          throw new Error('写入中断');
        }
        sent += n;
      }
      await fs.fsync(file.fd);
    } finally {
      await fs.close(file);
    }
  } catch (e) {
    throw new Error('文件写入失败，请检查剩余空间和访问权限');
  }
}

function encode(text: string): ArrayBuffer {
  if (text.length === 0) {
    return new ArrayBuffer(0);
  }
  return util.TextEncoder.create('utf-8').encodeInto(text).buffer as ArrayBuffer;
}

async function atomicText(path: string, text: string): Promise<void> {
  // The old complete version stays in place until the new one has been synced.
  await writeAll(path + '.tmp', encode(text), true);
  try {
    await fs.rename(path + '.tmp', path);
  } catch (e) {
    throw new Error('无法替换文件，已保留上次保存的版本');
  }
}

async function readImport(uri: string): Promise<Manuscript> {
  try {
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const size = (await fs.stat(file.fd)).size;
      if (size < 0 || size > MAX_IMPORT) {
        throw new Error('仅支持导入 2 MiB 以内的文稿');
      }
      const result = new Uint8Array(size);
      let received = 0;
      const buffer = new ArrayBuffer(Math.min(65536, size));
      while (received < size) {
        const n = await fs.read(file.fd, buffer, { length: Math.min(buffer.byteLength, size - received) });
        if (n <= 0) {
          throw new Error('文件内容不完整');
        }
        result.set(new Uint8Array(buffer, 0, n), received);
        received += n;
      }
      const text = size === 0 ? '' : util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(result);
      return new Manuscript(new fileUri.FileUri(uri).name.replace(/\.txt$/i, ''), text.replace(/^\uFEFF/, ''));
    } finally {
      await fs.close(file);
    }
  } catch (e) {
    throw new Error('导入失败，请检查 UTF-8 编码和 2 MiB 限制');
  }
}

export class Documents {
  private dir: string;
  private context: common.UIAbilityContext;
  private writes: Promise<void> = Promise.resolve();

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.dir = context.filesDir + '/drafts/';
  }

  async prepare(): Promise<void> {
    try {
      if (!(await fs.access(this.dir))) {
        await fs.mkdir(this.dir, true);
      }
    } catch (e) {
      throw new Error('无法打开本地文稿目录');
    }
  }

  private async describe(key: string, prefix: string): Promise<Draft> {
    try {
      const info = await fs.stat(this.dir + prefix + key);
      return new Draft(key, info.mtime * 1000);
    } catch (e) {
      // Keep the item accessible when only its metadata is unavailable.
      return new Draft(key, Number.parseInt(key.split('--')[0]));
    }
  }

  async list(archived: boolean = false): Promise<Draft[]> {
    const prefix = archived ? ARCHIVE_PREFIX : '';
    const result: Draft[] = [];
    let batch: Promise<Draft>[] = [];
    try {
      const names = await fs.listFile(this.dir);
      for (const name of names) {
        if (!name.startsWith(prefix)) {
          continue;
        }
        const key = name.slice(prefix.length);
        if (DRAFT_KEY.test(key)) {
          batch.push(this.describe(key, prefix));
        }
        if (batch.length >= META_BATCH) {
          result.push(...await Promise.all(batch));
          batch = [];
        }
      }
      result.push(...await Promise.all(batch));
    } catch (e) {
      throw new Error('无法列出本地文稿');
    }
    result.sort((a: Draft, b: Draft) => b.modified - a.modified);
    return result;
  }

  async latest(): Promise<Draft | undefined> {
    const path = this.dir + '.last';
    try {
      if (await fs.access(path)) {
        const key = await fs.readText(path);
        if (DRAFT_KEY.test(key) && await fs.access(this.dir + key)) {
          return new Draft(key);
        }
      }
    } catch (e) {
      console.warn('Recent document reference unavailable, using most recent draft');
    }
    return (await this.list())[0];
  }

  async activate(draft: Draft): Promise<void> {
    try {
      await atomicText(this.dir + '.last', draft.key);
    } catch (e) {
      // Failure to remember the selection must not roll back a completed rename.
      console.warn('Unable to remember recent document');
    }
  }

  async create(title: string, source: string): Promise<Draft> {
    const draft = new Draft(Date.now().toString() + '--' + fileName(title));
    await this.save(draft, source);
    await this.activate(draft);
    return draft;
  }

  private async move(from: string, to: string): Promise<void> {
    await this.writes;
    try {
      if (await fs.access(this.dir + to)) {
        throw new Error('文稿已存在');
      }
      await fs.rename(this.dir + from, this.dir + to);
    } catch (e) {
      throw new Error('无法移动文稿，原文件已保留');
    }
  }

  async archive(draft: Draft, restore: boolean): Promise<void> {
    const held = ARCHIVE_PREFIX + draft.key;
    await this.move(restore ? held : draft.key, restore ? draft.key : held);
  }

  async rename(draft: Draft, title: string): Promise<Draft> {
    const next = new Draft(draft.key.split('--')[0] + '--' + fileName(title));
    if (draft.key !== next.key) {
      await this.move(draft.key, next.key);
    }
    await this.activate(next);
    return next;
  }

  save(draft: Draft, text: string): Promise<void> {
    const path = this.dir + draft.key;
    const write = this.writes.then(() => atomicText(path, text));
    // Keep later writes runnable while returning the actual error to the editor.
    this.writes = write.catch(() => { console.warn('Draft write failed'); });
    return write;
  }

  async read(draft: Draft): Promise<string> {
    await this.writes;
    try {
      return await fs.readText(this.dir + draft.key);
    } catch (e) {
      throw new Error('无法读取本地文稿');
    }
  }

  async importTyp(): Promise<Manuscript | undefined> {
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['Typst 文稿|.typ,.txt'];
    const choices = await new picker.DocumentViewPicker(this.context).select(options);
    if (choices.length === 0) {
      return undefined;
    }
    return readImport(choices[0]);
  }

  async importOffered(uri: string): Promise<Manuscript> {
    if (!offeredName(uri)) {
      throw new Error('请通过文件管理器打开 .typ 文稿');
    }
    return readImport(uri);
  }

  // Only a generated identifier ever reaches native file I/O. Renaming or
  // archiving the editable draft leaves the immutable resource copy in place.
  projectPath(draft: Draft): string {
    return draft.project && DRAFT_KEY.test(draft.key) ? this.dir + draft.key.split('--')[0] + '.zip' : '';
  }

  private async copyProject(uri: string, path: string): Promise<void> {
    try {
      const source = await fs.open(uri, fs.OpenMode.READ_ONLY);
      try {
        const size = (await fs.stat(source.fd)).size;
        if (size <= 0 || size > MAX_ZIP) {
          throw new Error('请选择 16 MiB 以内的工程 ZIP');
        }
        const target = await fs.open(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
        try {
          await fs.copyFile(source.fd, target.fd);
          if ((await fs.stat(target.fd)).size !== size) {
            throw new Error('工程 ZIP 复制不完整');
          }
          await fs.fsync(target.fd);
        } finally {
          await fs.close(target);
        }
      } finally {
        await fs.close(source);
      }
    } catch (e) {
      throw new Error('复制工程失败，请检查读取权限、16 MiB 限制和剩余空间');
    }
  }

  async importProject(): Promise<OpenedProject | undefined> {
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['Typst 工程|.zip'];
    const choices = await new picker.DocumentViewPicker(this.context).select(options);
    if (!choices.length) {
      return undefined;
    }
    const uri = choices[0];
    const name = new fileUri.FileUri(uri).name.replace(/\.zip$/i, '');
    const draft = new Draft(Date.now().toString() + 'z--' + fileName(name));
    const path = this.projectPath(draft);
    let ownsCopy = false;
    try {
      if (!path || await fs.access(path)) {
        throw new Error('无法创建工程，请重试');
      }
      ownsCopy = true;
      await this.copyProject(uri, path);
      const result = await layout('', 1, 0, Operation.OpenProject, 0, 0, 0, path);
      if (result.report.error) {
        throw new Error(result.report.error.message);
      }
      const data = new Uint8Array(result.data);
      const text = !data.length ? '' : util.TextDecoder.create('utf-8', { fatal: true })
        .decodeToString(data).replace(/^\uFEFF/, '');
      await this.save(draft, text);
      await this.activate(draft);
      return { draft, text };
    } catch (e) {
      try {
        if (ownsCopy && await fs.access(path)) {
          await fs.unlink(path);
        }
      } catch (cleanupError) {
        console.warn('Failed to discard incomplete project copy');
      }
      throw new Error((e as Error).message || '无法导入工程');
    }
  }

  async exportFile(name: string, bytes: ArrayBuffer): Promise<boolean> {
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [name];
    const choices = await new picker.DocumentViewPicker(this.context).save(options);
    if (choices.length === 0) {
      return false;
    }
    await writeAll(choices[0], bytes, false);
    return true;
  }

  exportSource(name: string, source: string): Promise<boolean> {
    return this.exportFile(name, encode(source));
  }
}
