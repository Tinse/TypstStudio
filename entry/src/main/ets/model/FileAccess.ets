import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

const MAX_IMPORT = 2 * 1024 * 1024;
const MAX_ZIP = 16 * 1024 * 1024;
const CHUNK = 256 * 1024;
const INVALID_SEGMENT = /[\/\\\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]/;

// FileOpen may originate outside the system picker. Validate each decoded
// segment and use the original granted URI, never a reconstructed local path.
export function offeredName(uri: string): string {
  if (typeof uri !== 'string' || !uri || uri.length > 4096 || /[?#]/.test(uri)) {
    return '';
  }
  const match = /^file:\/\/([A-Za-z0-9_-][A-Za-z0-9_.-]*)\//.exec(uri);
  if (!match || match[1].toLowerCase() === 'com.tinse.typststudio') {
    return '';
  }
  try {
    const path = uri.slice(match[0].length);
    let last = '';
    for (const part of path.split('/')) {
      last = decodeURIComponent(part);
      if (!last || last === '.' || last === '..' || INVALID_SEGMENT.test(last)) {
        return '';
      }
    }
    const name = new fileUri.FileUri(uri).name;
    return /\.typ$/i.test(last) && /\.typ$/i.test(name) && !INVALID_SEGMENT.test(name) ? name : '';
  } catch (e) {
    return '';
  }
}

// Only messages we supply here may be shown to the user. SDK exceptions can
// contain provider paths or other details from an untrusted file.
export class DocumentError extends Error {}

async function withFile<T>(uri: string, mode: number, use: (fd: number) => Promise<T>): Promise<T> {
  try {
    const file = await fs.open(uri, mode);
    try {
      const result = await use(file.fd);
      if (mode !== fs.OpenMode.READ_ONLY) {
        await fs.fsync(file.fd);
      }
      return result;
    } finally {
      await fs.close(file);
    }
  } catch (e) {
    if (e instanceof DocumentError) {
      throw e;
    }
    throw new DocumentError(mode === fs.OpenMode.READ_ONLY ? '无法读取文件，请检查访问权限' :
      '文件写入失败，请检查剩余空间和访问权限');
  }
}

async function writeBytes(fd: number, bytes: ArrayBuffer, length: number): Promise<void> {
  let sent = 0;
  try {
    while (sent < length) {
      const n = await fs.write(fd, sent === 0 ? bytes : bytes.slice(sent, length), { length: length - sent });
      if (n <= 0 || n > length - sent) {
        break;
      }
      sent += n;
    }
  } catch (e) {
    throw new DocumentError('写入失败，请检查剩余空间');
  }
  if (sent !== length) {
    throw new DocumentError('文件写入中断');
  }
}

export function writeAll(uri: string, bytes: ArrayBuffer, create: boolean): Promise<void> {
  const mode = fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC | (create ? fs.OpenMode.CREATE : 0);
  return withFile<void>(uri, mode, (fd: number) => writeBytes(fd, bytes, bytes.byteLength));
}

export function encode(text: string): ArrayBuffer {
  return text.length === 0 ? new ArrayBuffer(0) :
    util.TextEncoder.create('utf-8').encodeInto(text).buffer as ArrayBuffer;
}

export function decode(data: Uint8Array): string {
  return data.length === 0 ? '' :
    util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(data).replace(/^\uFEFF/, '');
}

export async function atomicText(path: string, text: string): Promise<void> {
  // Keep the previous complete version in place until the new one has synced.
  const temp = path + '.tmp';
  try {
    await writeAll(temp, encode(text), true);
    await fs.rename(temp, path);
  } catch (e) {
    await discard(temp);
    throw new Error('无法保存文件，已保留上次保存的版本');
  }
}

export async function discard(path: string): Promise<void> {
  try {
    if (await fs.access(path)) {
      await fs.unlink(path);
    }
  } catch (e) {
    console.warn('Unable to discard partial private file');
  }
}

// Stop at the stat budget even if the provider grows during the copy.
// One extra byte distinguishes EOF from truncated data without saving it.
async function transfer(fd: number, size: number, target?: number): Promise<string> {
  const result = new Uint8Array(target === undefined ? size : 0);
  const buffer = new ArrayBuffer(Math.max(1, Math.min(CHUNK, size)));
  try {
    let received = 0;
    while (received < size) {
      const length = Math.min(buffer.byteLength, size - received);
      const n = await fs.read(fd, buffer, { length });
      if (n <= 0 || n > length) {
        throw new DocumentError('文件内容不完整，请重新选择');
      }
      if (target === undefined) {
        result.set(new Uint8Array(buffer, 0, n), received);
      } else {
        await writeBytes(target, buffer, n);
      }
      received += n;
    }
    if (await fs.read(fd, buffer, { length: 1 }) !== 0) {
      throw new DocumentError('文件在导入时发生变化，请重新选择');
    }
  } catch (e) {
    if (e instanceof DocumentError) {
      throw e;
    }
    throw new DocumentError('文件读取中断，请重新选择');
  }
  try {
    return decode(result);
  } catch (e) {
    throw new DocumentError('请使用 UTF-8 编码的文稿');
  }
}

export function readImport(uri: string, zipPath: string = ''): Promise<string> {
  return withFile<string>(uri, fs.OpenMode.READ_ONLY, async (fd: number): Promise<string> => {
    let size: number;
    try {
      const info = await fs.stat(fd);
      size = info.isFile() ? info.size : -1;
    } catch (e) {
      throw new DocumentError('无法获取文件大小');
    }
    if (!Number.isSafeInteger(size) || size < 0 || size > (zipPath ? MAX_ZIP : MAX_IMPORT) || (zipPath && !size)) {
      throw new DocumentError(zipPath ? '请选择 16 MiB 以内的工程 ZIP' : '请选择 2 MiB 以内的文稿');
    }
    if (!zipPath) {
      return transfer(fd, size);
    }
    const mode = fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC;
    return withFile<string>(zipPath, mode, (target: number) => transfer(fd, size, target));
  });
}
