use crate::project::Project;
use std::fs;
use std::path::Path;
use std::sync::atomic::{AtomicI64, Ordering};
use time::OffsetDateTime;
use typst::diag::{FileError, FileResult};
use typst::foundations::{Bytes, Datetime, Duration};
use typst::syntax::{FileId, Source};
use typst::text::{Font, FontBook};
use typst::utils::LazyHash;
use typst::{Library, LibraryExt, World};

/// A document sees its virtual main.typ and optional in-memory project assets.
/// Never resolve Typst paths against filesDir, which also contains other drafts.
pub struct StudioWorld {
    library: LazyHash<Library>,
    book: LazyHash<FontBook>,
    fonts: Vec<Font>,
    pub source: Source,
    pub project: Option<Project>,
    now: OffsetDateTime,
    local_offset: i32,
    valid_from: AtomicI64,
    valid_until: AtomicI64,
}

impl StudioWorld {
    pub fn new() -> Self {
        let mut fonts: Vec<_> = typst_assets::fonts()
            .flat_map(|bytes| Font::iter(Bytes::new(bytes)))
            .collect();
        append_system_fonts(&mut fonts, Path::new("/system/fonts"));
        let book = FontBook::from_fonts(&fonts);
        Self {
            library: LazyHash::new(Library::default()),
            book: LazyHash::new(book),
            fonts,
            source: Source::detached(""),
            project: None,
            now: OffsetDateTime::now_utc(),
            local_offset: 0,
            valid_from: AtomicI64::new(i64::MIN),
            valid_until: AtomicI64::new(i64::MAX),
        }
    }

    fn resources(&self) -> FileResult<&Project> {
        self.project
            .as_ref()
            .ok_or_else(|| FileError::Other(Some("当前文稿未包含所引用的文件或包".into())))
    }

    pub fn begin(&mut self, now: OffsetDateTime, offset: i32) {
        self.now = now;
        self.local_offset = offset;
        *self.valid_from.get_mut() = i64::MIN;
        *self.valid_until.get_mut() = i64::MAX;
    }

    /// UTC seconds for which every date used during compilation is valid.
    /// A document that never reads the date has no timer-based invalidation.
    pub fn validity(&self) -> Option<[i64; 2]> {
        let start = self.valid_from.load(Ordering::Relaxed);
        let end = self.valid_until.load(Ordering::Relaxed);
        (start != i64::MIN).then_some([start, end])
    }

    pub fn is_current(&self, now: OffsetDateTime, offset: i32) -> bool {
        offset == self.local_offset
            && self
                .validity()
                .is_none_or(|[start, end]| (start..end).contains(&now.unix_timestamp()))
    }
}

// Avoid loading the entire system font directory (especially emoji and all
// faces of a CJK collection). Typst's built-ins cover Latin, code and math.
fn append_system_fonts(fonts: &mut Vec<Font>, directory: &Path) {
    let Ok(entries) = fs::read_dir(directory) else {
        return;
    };
    let mut files: Vec<_> = entries
        .flatten()
        .filter_map(|entry| {
            let path = entry.path();
            let name = path.file_name()?.to_str()?.to_ascii_lowercase();
            if ![".ttf", ".otf", ".ttc"]
                .iter()
                .any(|ext| name.ends_with(ext))
            {
                return None;
            }
            if !(name.contains("cjk")
                || name.contains("sanssc")
                || name.contains("_sc")
                || name.contains("-sc")
                || name.contains("harmonyos")
                || name.contains("chinese"))
            {
                return None;
            }
            let priority = (
                !name.contains("sc"),
                !name.contains("regular"),
                name.len(),
                name,
            );
            Some((priority, path))
        })
        .collect();
    files.sort();
    for (_, path) in files {
        let Ok(data) = fs::read(path) else { continue };
        let mut candidates: Vec<_> = Font::iter(Bytes::new(data))
            .filter(|font| font.info().coverage.contains('中' as u32))
            .collect();
        candidates.sort_by_key(|f| !f.info().family.to_lowercase().contains("sc"));
        if let Some(font) = candidates.into_iter().next() {
            fonts.push(font);
            break;
        }
    }
}

impl World for StudioWorld {
    fn library(&self) -> &LazyHash<Library> {
        &self.library
    }
    fn book(&self) -> &LazyHash<FontBook> {
        &self.book
    }
    fn main(&self) -> FileId {
        self.source.id()
    }
    fn source(&self, id: FileId) -> FileResult<Source> {
        if id == self.main() {
            Ok(self.source.clone())
        } else {
            self.resources()?.source(id)
        }
    }
    fn file(&self, id: FileId) -> FileResult<Bytes> {
        if id == self.main() {
            // Source is an Arc-backed snapshot implementing AsRef<str>.
            // Preserve it across edits instead of copying the whole document.
            Ok(Bytes::from_string(self.source.clone()))
        } else {
            self.resources()?.file(id)
        }
    }
    fn font(&self, index: usize) -> Option<Font> {
        self.fonts.get(index).cloned()
    }
    fn today(&self, offset: Option<Duration>) -> Option<Datetime> {
        let seconds = offset
            .map(|v| v.seconds() as i64)
            .unwrap_or(self.local_offset as i64 * 60);
        let date = self.now.checked_add(time::Duration::seconds(seconds))?;
        // Different calls can use different UTC offsets, even in parallel.
        // Intersect their daily validity windows as part of World::today.
        let midnight = self.now.unix_timestamp() - date.unix_timestamp().rem_euclid(86_400);
        self.valid_from.fetch_max(midnight, Ordering::Relaxed);
        self.valid_until
            .fetch_min(midnight + 86_400, Ordering::Relaxed);
        Datetime::from_ymd(date.year(), date.month() as u8, date.day())
    }
}
