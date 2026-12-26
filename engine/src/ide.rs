use crate::editor::{Editor, Report};
use crate::world::StudioWorld;
use serde::Serialize;
use typst::World;
use typst::layout::{Abs, Point};
use typst_ide::{IdeWorld, Jump};

impl IdeWorld for StudioWorld {
    fn upcast(&self) -> &dyn World {
        self
    }
}

#[derive(Debug, Serialize)]
pub struct Suggestion {
    pub label: String,
    pub insert: String,
    pub caret: usize,
    pub end: usize,
}

impl Suggestion {
    // Typst IDE uses textual tabstops. Select the first one on insertion;
    // leave subsequent placeholder names editable as ordinary source.
    pub fn from_snippet(label: &str, snippet: &str) -> Self {
        let mut insert = String::new();
        let mut selection = None;
        let mut rest = snippet;
        while let Some((before, after)) = rest.split_once("${") {
            let Some((placeholder, tail)) = after.split_once('}') else {
                break;
            };
            insert.push_str(before);
            if selection.is_none() {
                let start = insert.encode_utf16().count();
                selection = Some((start, start + placeholder.encode_utf16().count()));
            }
            insert.push_str(placeholder);
            rest = tail;
        }
        insert.push_str(rest);
        let len = insert.encode_utf16().count();
        let (caret, end) = selection.unwrap_or((len, len));
        Self {
            label: label.into(),
            insert,
            caret,
            end,
        }
    }
}

impl Editor {
    pub fn complete(&mut self, text: &str, caret: usize) -> Report {
        // An incomplete expression is a normal editing state. Parsing is
        // sufficient for most suggestions, so don't force a fresh typeset.
        if self.world.source.text() != text {
            self.document = None;
            self.world.source.replace(text);
        }
        let mut report = Report::default();
        let source = &self.world.source;
        let Some(cursor) = source.lines().utf16_to_byte(caret) else {
            return report;
        };
        let Some((from, items)) =
            typst_ide::autocomplete(&self.world, self.document.as_ref(), source, cursor, true)
        else {
            return report;
        };
        let Some(prefix) = text.get(from..cursor) else {
            return report;
        };
        report.position = source.lines().byte_to_utf16(from);
        report.suggestions = items
            .iter()
            .filter(|item| item.label.starts_with(prefix) && item.label.len() <= 128)
            .filter_map(|item| {
                let snippet = item.apply.as_deref().unwrap_or(&item.label);
                (snippet.len() <= 512).then(|| Suggestion::from_snippet(&item.label, snippet))
            })
            .take(12)
            .collect();
        report
    }

    pub fn page_for_cursor(&self, caret: usize) -> Option<usize> {
        let doc = self.document.as_ref()?;
        let source = &self.world.source;
        let cursor = source.lines().utf16_to_byte(caret)?;
        typst_ide::jump_from_cursor(doc, source, cursor)
            .first()
            .map(|pos| pos.page.get())
    }

    pub fn source_at(&self, page: usize, x: f64, y: f64) -> Option<usize> {
        if !(0.0..=1.0).contains(&x) || !(0.0..=1.0).contains(&y) {
            return None;
        }
        let doc = self.document.as_ref()?;
        let frame = &doc.pages().get(page.checked_sub(1)?)?.frame;
        let size = frame.size();
        let click = Point::new(Abs::pt(size.x.to_pt() * x), Abs::pt(size.y.to_pt() * y));
        // External links must never cause navigation during a source lookup.
        let Jump::File(id, byte) =
            typst_ide::jump_from_click_in_frame(&self.world, doc, frame, click)?
        else {
            return None;
        };
        if id != self.world.main() {
            return None;
        }
        self.world.source.lines().byte_to_utf16(byte)
    }
}
