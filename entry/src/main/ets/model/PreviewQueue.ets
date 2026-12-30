// Debounce edits and serialize expensive native requests. If a render is
// already running, retain only the most recent request once its delay expires.
export class PreviewQueue {
  private render: (id: number) => Promise<void>;
  private timer: number = -1;
  private rendering: boolean = false;
  private ready: boolean = false;
  private version: number = 0;

  constructor(render: (id: number) => Promise<void>) {
    this.render = render;
  }

  current(): number { return this.version; }

  hasWork(): boolean { return this.rendering || this.ready || this.timer !== -1; }

  cancel(): void {
    clearTimeout(this.timer);
    this.timer = -1;
    this.ready = false;
    this.version++;
  }

  schedule(delay: number): void {
    this.cancel();
    const id = this.version;
    this.timer = setTimeout(() => {
      if (id === this.version) {
        this.timer = -1;
        this.ready = true;
        this.drain();
      }
    }, delay);
  }

  private async drain(): Promise<void> {
    if (this.rendering) {
      return;
    }
    this.rendering = true;
    while (this.ready) {
      this.ready = false;
      try {
        await this.render(this.version);
      } catch (e) {
        // The page normally reports render errors. Never stall future edits
        // if its UI context was destroyed during a callback.
        console.warn('Preview callback interrupted');
      }
    }
    this.rendering = false;
  }
}
