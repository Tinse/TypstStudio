use crate::editor::{Editor, Notice};
use serde::Serialize;
use typst::WorldExt;
use typst::foundations::{NativeElement, StyleChain};
use typst::introspection::Introspector;
use typst::model::HeadingElem;

#[derive(Serialize, Debug)]
pub struct Section {
    pub title: String,
    pub level: usize,
    pub page: usize,
    pub start: Option<usize>,
}

#[derive(Serialize, Debug)]
#[serde(rename_all = "camelCase")]
pub struct DocumentIndex {
    pub resources: Vec<String>,
    pub sections: Vec<Section>,
    pub more_sections: bool,
    pub issues: Vec<Notice>,
    pub more_issues: bool,
}

impl Editor {
    /// Query the laid out headings on demand. This uses the same selector as
    /// typst-pdf's outline, so generated headings and actual pages are included.
    pub fn index(&self) -> DocumentIndex {
        let mut index = DocumentIndex {
            resources: self
                .world
                .project
                .as_ref()
                .map_or_else(Vec::new, |p| p.names()),
            sections: Vec::new(),
            more_sections: false,
            issues: self.issues.clone(),
            more_issues: self.more_issues,
        };
        let Some(doc) = &self.document else {
            return index;
        };
        let styles = StyleChain::default();
        let intro = doc.introspector();
        for elem in intro.query(&HeadingElem::ELEM.select()).iter() {
            let Some(heading) = elem.to_packed::<HeadingElem>() else {
                continue;
            };
            if !heading.outlined.get(styles) {
                continue;
            }
            let Some(page) = elem.location().and_then(|loc| intro.page(loc)) else {
                continue;
            };
            if index.sections.len() == 256 {
                index.more_sections = true;
                break;
            }
            let start = elem
                .span()
                .id()
                .filter(|id| *id == self.world.source.id())
                .and_then(|_| self.world.range(elem.span()))
                .and_then(|r| self.world.source.lines().byte_to_utf16(r.start));
            let text = heading.body.plain_text();
            index.sections.push(Section {
                title: text.trim().chars().take(128).collect(),
                level: heading.resolve_level(styles).get(),
                page: page.get(),
                start,
            });
        }
        index
    }
}
