// These are private filenames, never paths from a file picker or a Want.
// Keep the original key format so drafts created by older versions still open.
const DRAFT_KEY = /^\d{1,16}z?--[^/\\\x00-\x1f]+\.typ$/;
const UNSAFE_TITLE = /[\\/:*?"<>|\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]/g;

export function isDraftKey(key: string): boolean {
  return DRAFT_KEY.test(key);
}

export function fileName(title: string): string {
  const name = title.trim().replace(/\.typ$/i, '').replace(UNSAFE_TITLE, '_')
    .slice(0, 64).replace(/[\uD800-\uDBFF]$/, '').trim();
  return (name || '未命名') + '.typ';
}

export class Draft {
  readonly key: string;
  readonly modified: number;
  readonly project: boolean;
  readonly label: string;

  constructor(key: string, modified: number = Date.now()) {
    if (!isDraftKey(key)) {
      throw new Error('文稿标识无效');
    }
    this.key = key;
    this.modified = modified;
    this.project = /^\d+z--/.test(key);
    const name = key.slice(key.indexOf('--') + 2).replace(UNSAFE_TITLE, '_');
    this.label = this.project ? name.replace(/\.typ$/i, '.zip') : name;
  }

  id(): string {
    return this.key.slice(0, this.key.indexOf('--'));
  }
}
