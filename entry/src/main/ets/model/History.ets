class Edit {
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
  private units: number = 0;
  private lastTime: number = 0;
  private lastEnd: number = -1;

  private push(stack: Edit[], text: string, caret: number): void {
    stack.push(new Edit(text, caret));
    this.units += text.length;
    // Shared budget for both stacks. The oldest entry of a stack is always
    // the farthest from the current edit in that direction.
    while (this.units > 4 * 1024 * 1024 || this.back.length + this.forward.length > 80) {
      const larger = this.back.length > this.forward.length ? this.back : this.forward;
      this.units -= larger[0].text.length;
      larger.shift();
    }
  }

  remember(old: string, next: string, caret: number, discrete: boolean): void {
    const now = Date.now();
    const delta = next.length - old.length;
    if (this.forward.length) {
      for (const item of this.forward) { this.units -= item.text.length; }
      this.forward.length = 0;
    }
    if (discrete || this.lastEnd !== caret || now < this.lastTime || now - this.lastTime > 550 || Math.abs(delta) > 2) {
      this.push(this.back, old, caret);
    } else if (this.back.length && this.back[this.back.length - 1].text === next) {
      // Typing followed by immediate deletion may return to the original
      // snapshot. Do not leave a no-op undo entry or a stale button state.
      this.back.pop();
      this.units -= next.length;
      this.lastEnd = -1;
      return;
    }
    this.lastTime = now;
    this.lastEnd = discrete ? -1 : caret + delta;
  }

  move(redo: boolean, text: string, caret: number): Edit | undefined {
    const entry = redo ? this.forward.pop() : this.back.pop();
    if (entry) {
      this.units -= entry.text.length;
      this.push(redo ? this.back : this.forward, text, caret);
      this.lastEnd = -1;
    }
    return entry;
  }

  canUndo(): boolean { return this.back.length > 0; }
  canRedo(): boolean { return this.forward.length > 0; }
}
