export class Edit {
  text: string;
  caret: number;
  constructor(text: string, caret: number) {
    this.text = text;
    this.caret = caret;
  }
}

export class History {
  private back: Edit[] = [];
  private forward: Edit[] = [];
  private lastTime: number = 0;
  private lastEnd: number = -1;

  private trim(): void {
    // Shared budget for both stacks. The oldest entry of a stack is always
    // the farthest from the current edit in that direction.
    let units = 0;
    for (const item of this.back) { units += item.text.length; }
    for (const item of this.forward) { units += item.text.length; }
    while (units > 4194304 || this.back.length + this.forward.length > 80) {
      const stack = this.back.length > this.forward.length ? this.back : this.forward;
      units -= stack[0].text.length;
      stack.shift();
    }
  }

  remember(old: string, next: string, caret: number, discrete: boolean): void {
    const now = Date.now();
    const delta = next.length - old.length;
    if (discrete || this.lastEnd !== caret || now - this.lastTime > 550 || Math.abs(delta) > 2) {
      this.back.push(new Edit(old, caret));
    }
    this.lastTime = discrete ? 0 : now;
    this.lastEnd = caret + delta;
    this.forward = [];
    this.trim();
  }

  move(redo: boolean, text: string, caret: number): Edit | undefined {
    const entry = redo ? this.forward.pop() : this.back.pop();
    if (entry) {
      const other = redo ? this.back : this.forward;
      other.push(new Edit(text, caret));
      this.lastTime = 0;
      this.trim();
    }
    return entry;
  }

  canUndo(): boolean { return this.back.length > 0; }
  canRedo(): boolean { return this.forward.length > 0; }
}
