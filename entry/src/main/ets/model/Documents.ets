import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { Draft, fileName, isDraftKey } from './Draft';
import { atomicText, decode, discard, DocumentError, encode, offeredName, readImport, writeAll } from './FileAccess';
import { layout, Operation } from './Typesetter';

export interface OpenedDraft {
  draft: Draft;
  text: string;
}

interface PendingSave {
  path: string;
  text: string;
  done: Promise<void>;
}

const ARCHIVE_PREFIX = 'archive--';
const META_BATCH = 12;

export class Documents {
  private dir: string;
  private lastId: number = 0;
  private context: common.UIAbilityContext;
  private writes: Promise<void> = Promise.resolve();
  private pending?: PendingSave;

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
        if (isDraftKey(key)) {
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
        if (isDraftKey(key) && await fs.access(this.dir + key)) {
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

  // Distinct imports can share the same clock tick. After a clock reset or a
  // restart, never overwrite a previously saved draft, archive or project ZIP.
  private async allocate(title: string, project: boolean): Promise<Draft> {
    const suffix = (project ? 'z--' : '--') + fileName(title);
    while (true) {
      this.lastId = Math.max(Date.now(), this.lastId + 1);
      const draft = new Draft(this.lastId.toString() + suffix);
      try {
        if (!(await fs.access(this.dir + draft.key)) && !(await fs.access(this.dir + ARCHIVE_PREFIX + draft.key)) &&
          (!project || !(await fs.access(this.projectPath(draft))))) {
          return draft;
        }
      } catch (e) {
        throw new DocumentError('无法检查文稿是否已存在');
      }
    }
  }

  async create(title: string, source: string): Promise<Draft> {
    const draft = await this.allocate(title, false);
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
    const next = new Draft(draft.id() + '--' + fileName(title));
    if (draft.key !== next.key) {
      await this.move(draft.key, next.key);
    }
    await this.activate(next);
    return next;
  }

  save(draft: Draft, text: string): Promise<void> {
    const path = this.dir + draft.key;
    // Autosave, Ctrl+S and page hide may request the very same snapshot.
    // Only join the tail: A -> B -> A must still end with A on disk.
    if (this.pending && this.pending.path === path && this.pending.text === text) {
      return this.pending.done;
    }
    const done = this.writes.then(() => atomicText(path, text));
    this.pending = { path, text, done };
    const clear = (): void => {
      if (this.pending?.done === done) {
        this.pending = undefined;
      }
    };
    // Return the original error to every waiter while keeping the queue usable.
    this.writes = done.then(clear, clear);
    return done;
  }

  async read(draft: Draft): Promise<string> {
    await this.writes;
    try {
      return await fs.readText(this.dir + draft.key);
    } catch (e) {
      throw new Error('无法读取本地文稿');
    }
  }

  private async select(filter: string): Promise<string | undefined> {
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = [filter];
    const choices = await new picker.DocumentViewPicker(this.context).select(options);
    return choices[0];
  }

  async importTyp(offered?: string): Promise<OpenedDraft | undefined> {
    if (offered !== undefined && !offeredName(offered)) {
      throw new DocumentError('请通过文件管理器打开 .typ 文稿');
    }
    const uri = offered ?? await this.select('Typst 文稿|.typ,.txt');
    if (!uri) {
      return undefined;
    }
    const name = new fileUri.FileUri(uri).name.replace(/\.txt$/i, '');
    const text = await readImport(uri);
    const draft = await this.create(name, text);
    return { draft, text };
  }

  // Only a generated identifier ever reaches native file I/O. Renaming or
  // archiving the editable draft leaves the immutable resource copy in place.
  projectPath(draft: Draft): string {
    return draft.project ? this.dir + draft.id() + '.zip' : '';
  }

  async importProject(): Promise<OpenedDraft | undefined> {
    const uri = await this.select('Typst 工程|.zip');
    if (!uri) {
      return undefined;
    }
    const name = new fileUri.FileUri(uri).name.replace(/\.zip$/i, '');
    const draft = await this.allocate(name, true);
    const path = this.projectPath(draft);
    try {
      await readImport(uri, path);
      const result = await layout('', 1, 0, Operation.OpenProject, 0, 0, 0, path);
      if (result.report.error) {
        throw new DocumentError(result.report.error.message);
      }
      const text = decode(new Uint8Array(result.data));
      await this.save(draft, text);
      await this.activate(draft);
      return { draft, text };
    } catch (e) {
      await discard(path);
      throw e instanceof DocumentError ? e : new DocumentError('无法导入工程，请检查存储空间');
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
