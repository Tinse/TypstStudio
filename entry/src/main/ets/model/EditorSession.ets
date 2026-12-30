import { History } from './History';

export class EditorPort {
  start: number = 0;
  end: number = 0;
  select: (a: number, b: number) => void = () => {};
  replace: (text: string) => void = () => {};
}

// The selection lives in UTF-16 offsets, the same units used by both
// ArkUI editors and by the IDE bridge. Only the view owns native controllers.
export class EditorSession {
  readonly port: EditorPort = new EditorPort();
  readonly history: History = new History();
  text: string;
  private changed: () => void;

  constructor(text: string, changed: () => void) {
    this.text = text;
    this.changed = changed;
  }

  edit(next: string, discrete: boolean = false, historyMove: boolean = false): void {
    if (this.text === next) {
      return;
    }
    if (!historyMove) {
      this.history.remember(this.text, next, this.port.start, discrete);
    }
    this.text = next;
    this.changed();
    if (discrete) {
      this.port.replace(next);
    }
  }

  undo(redo: boolean): void {
    const item = this.history.move(redo, this.text, this.port.start);
    if (item) {
      this.edit(item.text, true, true);
      this.port.select(item.caret, item.caret);
    }
  }

  insert(prefix: string, suffix: string = ''): void {
    const a = Math.max(0, Math.min(this.port.start, this.text.length));
    const b = Math.max(a, Math.min(this.port.end, this.text.length));
    const content = this.text.slice(a, b);
    this.edit(this.text.slice(0, a) + prefix + content + suffix + this.text.slice(b), true);
    this.port.select(a + prefix.length, b + prefix.length);
  }

  find(term: string, replacement?: string): boolean {
    if (!term) {
      return false;
    }
    let from = this.port.end;
    if (replacement !== undefined && this.text.slice(this.port.start, from) === term) {
      const pos = this.port.start;
      this.edit(this.text.slice(0, pos) + replacement + this.text.slice(from), true);
      from = pos + replacement.length;
      this.port.select(from, from);
    }
    let where = this.text.indexOf(term, from);
    if (where < 0 && from > 0) {
      where = this.text.indexOf(term);
    }
    if (where < 0) {
      return false;
    }
    this.port.select(where, where + term.length);
    return true;
  }
}
