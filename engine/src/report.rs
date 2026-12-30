//! Serializable replies shared by layout, navigation and IDE requests.
//! This module has no dependency on the editor or on a loaded document.
use serde::Serialize;

#[derive(Debug, Serialize)]
pub struct Suggestion {
    pub label: String,
    pub insert: String,
    pub caret: usize,
    pub end: usize,
}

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

#[derive(Serialize, Default, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Report {
    pub index: Option<DocumentIndex>,
    pub validity: Option<[i64; 2]>,
    pub position: Option<usize>,
    pub suggestions: Vec<Suggestion>,
    pub pages: usize,
    pub page: usize,
    pub width: u32,
    pub height: u32,
    pub error: Option<Notice>,
    pub warning: Option<Notice>,
    // Tests and benchmarks observe the cache without adding a wire field.
    #[cfg(test)]
    #[serde(skip)]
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
