use crate::MAX_SOURCE;
use crate::report::{Notice, Report};
use crate::world::StudioWorld;
use std::time::Instant;
use time::OffsetDateTime;
use typst::diag::{Severity, SourceDiagnostic};
use typst::utils::Scalar;
use typst::{World, WorldExt};
use typst_layout::PagedDocument;
use typst_render::RenderOptions;

const MAX_EDGE: f64 = 2400.0;
const MAX_PIXELS: f64 = 3_200_000.0;

pub struct Editor {
    pub(crate) world: StudioWorld,
    pub(crate) document: Option<PagedDocument>,
    pub(crate) issues: Vec<Notice>,
    pub(crate) more_issues: bool,
}

impl Editor {
    pub fn new() -> Self {
        Self {
            world: StudioWorld::new(),
            document: None,
            issues: Vec::new(),
            more_issues: false,
        }
    }

    fn locate(&self, diagnostic: &SourceDiagnostic) -> Notice {
        let mut notice = Notice {
            message: diagnostic.message.chars().take(512).collect(),
            warning: diagnostic.severity == Severity::Warning,
            ..Default::default()
        };
        let Some(span) = self.world.range(diagnostic.span) else {
            return notice;
        };
        if let Some(id) = diagnostic.span.id()
            && id != self.world.main()
        {
            // Never use the byte offset of a read-only child to select a
            // range in main.typ. Keep the real file and location visible.
            if let Ok(child) = self.world.source(id)
                && let Some((line, column)) = child.lines().byte_to_line_column(span.start)
            {
                notice.message = format!(
                    "{}:{}:{}  {}",
                    id.vpath().get_without_slash(),
                    line + 1,
                    column + 1,
                    notice.message
                );
            }
            return notice;
        }
        let lines = self.world.source.lines();
        if let Some((line, column)) = lines.byte_to_line_column(span.start) {
            notice.line = line + 1;
            notice.column = column + 1;
            // ArkUI selection indices are UTF-16, not UTF-8 byte offsets.
            notice.start = lines.byte_to_utf16(span.start).unwrap_or(0);
            notice.end = lines.byte_to_utf16(span.end).unwrap_or(notice.start);
        }
        notice
    }

    pub fn process(
        &mut self,
        text: &str,
        page: usize,
        width: u32,
        pdf: bool,
        offset: i32,
    ) -> (Report, Vec<u8>) {
        let report = self.layout(text, offset);
        self.output(report, page, width, pdf)
    }

    pub fn invalidate(&mut self) {
        self.document = None;
        self.issues.clear();
        self.more_issues = false;
    }

    /// Compile at most once for a given source, resource set and date window.
    /// Keep failed diagnostics as well, e.g. when opening the Issues sheet.
    pub fn layout(&mut self, text: &str, offset: i32) -> Report {
        let start = Instant::now();
        if text.len() > MAX_SOURCE {
            self.invalidate();
            return Report::failed("源文件超过 2 MiB，无法排版");
        }
        let now = OffsetDateTime::now_utc();
        let same_text = text == self.world.source.text();
        let reused = same_text
            && (self.document.is_some() || !self.issues.is_empty())
            && self.world.is_current(now, offset);
        if !reused {
            self.invalidate();
            self.world.begin(now, offset);
            if !same_text {
                self.world.source.replace(text);
            }
            let result = typst::compile::<PagedDocument>(&self.world);
            let errors = result
                .output
                .as_ref()
                .err()
                .map_or(&[][..], |e| e.as_slice());
            self.more_issues = errors.len() + result.warnings.len() > 32;
            self.issues = errors
                .iter()
                .chain(&result.warnings)
                .take(32)
                .map(|e| self.locate(e))
                .collect();
            typst::comemo::evict(2);
            self.document = result.output.ok();
        }
        let mut report = Report {
            #[cfg(test)]
            reused,
            validity: self.world.validity(),
            layout_ms: start.elapsed().as_millis() as u64,
            ..Report::default()
        };
        if let Some(document) = &self.document {
            report.pages = document.pages().len();
            report.warning = self.issues.first().cloned();
        } else {
            report.error = Some(self.issues.first().cloned().unwrap_or_else(|| Notice {
                message: "无法排版文稿".into(),
                ..Notice::default()
            }));
        }
        report
    }

    pub fn output(
        &self,
        mut report: Report,
        page: usize,
        width: u32,
        pdf: bool,
    ) -> (Report, Vec<u8>) {
        let Some(document) = &self.document else {
            return (report, Vec::new());
        };
        let render = Instant::now();
        let data = if pdf {
            match typst_pdf::pdf(document, &typst_pdf::PdfOptions::default()) {
                Ok(bytes) => bytes,
                Err(errors) => {
                    report.error = errors.first().map(|e| self.locate(e));
                    vec![]
                }
            }
        } else if width == 0 {
            // The editor needs diagnostics and a page count, but no pixel buffer.
            report.page = page.min(report.pages).max(1);
            return (report, Vec::new());
        } else if report.pages == 0 {
            return (Report::failed("当前文稿没有可预览的页面"), vec![]);
        } else {
            report.page = page.clamp(1, report.pages);
            let page = &document.pages()[report.page - 1];
            let size = page.frame.size();
            let (w, h) = (size.x.to_pt(), size.y.to_pt());
            if !w.is_finite() || !h.is_finite() || w <= 0.0 || h <= 0.0 {
                return (Report::failed("页面尺寸无效"), vec![]);
            }
            let scale = (width.clamp(320, 1920) as f64 / w)
                .min(MAX_EDGE / w.max(h))
                .min((MAX_PIXELS / (w * h)).sqrt())
                .min(6.0);
            let pixels = typst_render::render(
                page,
                &RenderOptions {
                    pixel_per_pt: Scalar::new(scale),
                    ..Default::default()
                },
            );
            report.width = pixels.width();
            report.height = pixels.height();
            pixels.take()
        };
        report.render_ms = render.elapsed().as_millis() as u64;
        (report, data)
    }
}
