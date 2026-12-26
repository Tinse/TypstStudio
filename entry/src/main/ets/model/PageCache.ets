import { util } from '@kit.ArkTS';
import { image } from '@kit.ImageKit';
import { Report } from './Typesetter';

export interface PreviewPage {
  report: Report;
  pixels: image.PixelMap;
  decoded: boolean;
}

// Only cache pages rendered at the current zoom, window width and revision.
// An Image may still own a PixelMap after eviction. Leave visible and
// in-flight pages to ArkUI. Explicitly release only unused decoded bitmaps.
export class PageCache {
  private pages: util.LRUCache<number, PreviewPage> = new util.LRUCache<number, PreviewPage>(2);
  private generation: string = '';
  private validity: number[] | null = null;
  private displayed: number = 0;

  didDecode(page: number): void {
    for (const item of this.pages.values()) {
      if (item.report.page === page) {
        item.decoded = true;
        this.displayed = page;
      }
    }
  }

  prepare(revision: number, width: number): void {
    const time = new Date();
    const now = time.getTime() / 1000;
    const id = revision + '/' + width + '/' + time.getTimezoneOffset();
    const dates = this.validity;
    if (this.generation !== id || (dates && (now < dates[0] || now >= dates[1]))) {
      this.clear();
      this.generation = id;
    }
  }

  get(page: number): PreviewPage | undefined {
    const item = this.pages.get(page);
    if (item) {
      item.decoded = false;
      this.displayed = 0;
    }
    return item;
  }

  put(page: PreviewPage, visiblePage: number): void {
    if (!this.generation) {
      return;
    }
    this.validity = page.report.validity;
    const oldest = this.pages.values()[0];
    // Keep the sum of cached pixel payloads within 16 MiB, even with tall
    // pages or a change of paper size in the middle of a document.
    this.pages.put(page.report.page, page);
    let bytes = 0;
    const recent = this.pages.values().reverse();
    for (const item of recent) {
      bytes += item.pixels.getPixelBytesNumber();
      if (bytes > 16 * 1024 * 1024) {
        this.pages.remove(item.report.page);
      }
    }
    // Wait for *both* the old image and its visible successor to have
    // completed loading. Never release a retained or currently visible map.
    if (oldest && oldest.decoded && this.displayed === visiblePage &&
      oldest.report.page !== visiblePage && !this.pages.keys().includes(oldest.report.page)) {
      oldest.pixels.release().catch(() => console.warn('Cannot release evicted preview'));
    }
    this.displayed = 0;
  }

  clear(): void {
    this.pages.clear();
    this.generation = '';
    this.validity = null;
    this.displayed = 0;
  }
}
