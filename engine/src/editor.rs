use crate::ide::Suggestion;
use crate::world::StudioWorld;
use serde::Serialize;
use std::time::Instant;
use time::OffsetDateTime;
use typst::diag::{Severity, SourceDiagnostic};
use typst::utils::Scalar;
use typst::{World, WorldExt};
use typst_layout::PagedDocument;
use typst_render::RenderOptions;

pub const MAX_SOURCE: usize = 2 * 1024 * 1024;
const MAX_EDGE: f64 = 2400.0;
const MAX_PIXELS: f64 = 3_200_000.0;

#[derive(Serialize, Default, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Notice {
    pub message: String,
    pub warning: bool,
    pub line: usize,
    pub column: usize,
    pub start: usize,
    pub end: usize,
}

#[derive(Serialize, Default, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Report {
    pub index: Option<crate::navigation::DocumentIndex>,
    pub validity: Option<[i64; 2]>,
    pub position: Option<usize>,
    pub suggestions: Vec<Suggestion>,
    pub pages: usize,
    pub page: usize,
    pub width: u32,
    pub height: u32,
    pub error: Option<Notice>,
    pub warning: Option<Notice>,
    pub reused: bool,
    pub layout_ms: u64,
    pub render_ms: u64,
}

impl Report {
    pub fn failed(message: &str) -> Self {
        Self {
            error: Some(Notice {
                message: message.into(),
                ..Default::default()
            }),
            ..Default::default()
        }
    }
}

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
        let start = Instant::now();
        if text.len() > MAX_SOURCE {
            return (Report::failed("源文件超过 2 MiB，无法排版"), vec![]);
        }
        let now = OffsetDateTime::now_utc();
        let mut report = Report::default();
        let reused = self.document.is_some()
            && text == self.world.source.text()
            && self.world.is_current(now, offset);
        if !reused {
            self.document = None;
            self.world.begin(now, offset);
            self.world.source.replace(text);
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
            match result.output {
                Ok(output) => self.document = Some(output),
                Err(_) => {
                    report.error = self.issues.first().cloned();
                    report.layout_ms = start.elapsed().as_millis() as u64;
                    return (report, vec![]);
                }
            }
        }
        let document = self.document.as_ref().expect("layout succeeded");
        report.reused = reused;
        report.validity = self.world.validity();
        report.warning = self.issues.first().cloned();
        report.pages = document.pages().len();
        report.layout_ms = start.elapsed().as_millis() as u64;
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
