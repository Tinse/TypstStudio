import { image } from '@kit.ImageKit';

export interface NativeReply {
  meta: string;
  data: ArrayBuffer;
  pixels?: image.PixelMap;
}
/** JSON report with an optional single-page PixelMap, PDF, UTF-8 main file or project ZIP. */
export const process: (text: string, page: number, width: number, action: number,
  offsetMinutes: number, caret: number, x: number, y: number, projectPath: string) => Promise<NativeReply>;
