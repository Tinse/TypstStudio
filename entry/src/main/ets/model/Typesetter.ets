import engine, { NativeReply } from 'libstudio.so';
import { image } from '@kit.ImageKit';

export enum Operation { Layout, Pdf, Complete, FollowCaret, Locate, Trim, Inspect, OpenProject, ExportProject }

export interface Suggestion {
  label: string;
  insert: string;
  caret: number;
  end: number;
}

export interface Notice {
  message: string;
  warning?: boolean;
  line: number;
  column: number;
  start: number;
  end: number;
}

export interface Section {
  title: string;
  level: number;
  page: number;
  start: number | null;
}

export interface DocumentIndex {
  resources: string[];
  sections: Section[];
  moreSections: boolean;
  issues: Notice[];
  moreIssues: boolean;
}

export interface Report {
  index: DocumentIndex | null;
  validity: number[] | null;
  position: number | null;
  suggestions: Suggestion[];
  page: number;
  pages: number;
  width: number;
  height: number;
  error: Notice | null;
  warning: Notice | null;
  layoutMs: number;
  renderMs: number;
}

export class Layout {
  report: Report;
  data: ArrayBuffer;
  pixels: image.PixelMap | undefined;
  constructor(reply: NativeReply) {
    this.report = JSON.parse(reply.meta) as Report;
    this.data = reply.data;
    this.pixels = reply.pixels;
  }
}

export async function layout(source: string, page: number, width: number, action: Operation,
  caret: number = 0, x: number = 0, y: number = 0, projectPath: string = ''): Promise<Layout> {
  // Code Linter needs the explicit return type at the native-module boundary.
  const work: Promise<NativeReply> = engine.process(source, page, width, action,
    -new Date().getTimezoneOffset(), caret, x, y, projectPath);
  return new Layout(await work);
}
