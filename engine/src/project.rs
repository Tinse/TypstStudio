//! Read-only virtual files from a user-selected offline project. Nothing is
//! extracted to disk. ArkTS keeps the editable main.typ separate from the ZIP.
use crate::MAX_SOURCE;
use std::collections::BTreeMap;
use std::fs::File;
use std::io::{BufReader, Cursor, Read, Seek, Write};
use std::sync::OnceLock;
use typst::diag::{FileError, FileResult};
use typst::foundations::Bytes;
use typst::syntax::{FileId, Source, VirtualPath, VirtualRoot};
use zip::unstable::read::ZipIterable;
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipArchive, ZipWriter};

#[cfg(test)]
#[path = "project_tests.rs"]
mod tests;

const MAX_ARCHIVE: u64 = 16 * 1024 * 1024;
const MAX_RESOURCES: u64 = 12 * 1024 * 1024;
const MAX_ENTRIES: usize = 128;
const BAD_ZIP: &str = "无法读取工程，请使用未加密的普通 ZIP 或 Deflate 格式";
const UNSAFE: &str = "工程包含不支持的文件路径、链接或重复条目";
const MISSING: &str = "请在 ZIP 根目录或唯一的顶层文件夹内放置 main.typ";
const BAD_TEXT: &str = "main.typ 必须使用 UTF-8 编码";
const TOO_LARGE: &str = "工程资源限 12 MiB，主文件和子文稿各限 2 MiB";

struct Asset {
    bytes: Bytes,
    source: OnceLock<Source>,
}

pub struct Project {
    pub path: String,
    assets: BTreeMap<String, Asset>,
}

fn normal_path(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 384
        && !name.contains(['\\', ':', '*', '?', '"', '<', '>', '|'])
        && !name.chars().any(|c| {
            c.is_control() || matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
        })
        && name
            .split('/')
            .all(|s| !s.is_empty() && !s.ends_with(['.', ' ']))
        && VirtualPath::new(name).is_ok_and(|v| v.get_without_slash() == name)
}

fn supported(name: &str) -> bool {
    let Some((_, ext)) = name.rsplit_once('.') else {
        return false;
    };
    matches!(
        ext.to_ascii_lowercase().as_str(),
        "typ"
            | "png"
            | "jpg"
            | "jpeg"
            | "gif"
            | "webp"
            | "svg"
            | "pdf"
            | "bib"
            | "yml"
            | "yaml"
            | "csl"
            | "csv"
            | "tsv"
            | "json"
            | "xml"
            | "toml"
            | "txt"
    )
}

impl Project {
    /// Only ArkTS supplies this immutable, app-private file. Typst never
    /// passes filesystem paths to this method, even for absolute references.
    pub fn load(path: &str) -> Result<(Self, Vec<u8>), String> {
        let file = File::open(path).map_err(|_| "无法打开工程资源，仍可导出主文件")?;
        let info = file.metadata().map_err(|_| BAD_ZIP)?;
        if !info.is_file() || info.len() > MAX_ARCHIVE {
            return Err("工程 ZIP 不能超过 16 MiB".into());
        }
        Self::decode(path, BufReader::new(file))
    }

    fn decode<R: Read + Seek>(path: &str, mut input: R) -> Result<(Self, Vec<u8>), String> {
        // Check the central-directory count before ZipArchive allocates an
        // index for every entry. ZipIterable requires the exact pinned zip API.
        let count = ZipIterable::try_new(&mut input, Default::default())
            .map_err(|_| BAD_ZIP)?
            .len();
        if count > MAX_ENTRIES {
            return Err("工程最多支持 128 个文件和目录".into());
        }
        let mut zip = ZipArchive::new(input).map_err(|_| BAD_ZIP)?;
        // Includes duplicate names, overlaps (also headers), inconsistent
        // local names, and local entries missing from the directory.
        if zip.len() != count || zip.validate_header_consistency().is_err() {
            return Err(UNSAFE.into());
        }

        let mut items = BTreeMap::new();
        let mut total = 0_u64;
        for i in 0..zip.len() {
            let file = zip.by_index(i).map_err(|_| BAD_ZIP)?;
            if file.encrypted() || file.is_symlink() || file.enclosed_name().is_none() {
                return Err(UNSAFE.into());
            }
            let raw = file.name().map_err(|_| "文件名必须为 UTF-8")?;
            let name = raw.strip_suffix('/').unwrap_or(&raw);
            if !normal_path(name) {
                return Err(UNSAFE.into());
            }
            if file.is_dir() {
                continue;
            }
            if !file.is_file() || !supported(name) {
                return Err(format!(
                    "不支持工程中的文件 {}",
                    name.chars().take(80).collect::<String>()
                ));
            }
            let name = name.to_owned();
            let size = file.size();
            total = total.checked_add(size).ok_or(TOO_LARGE)?;
            if total > MAX_RESOURCES + MAX_SOURCE as u64
                || (name.to_ascii_lowercase().ends_with(".typ") && size > MAX_SOURCE as u64)
                || size > MAX_RESOURCES
            {
                return Err(TOO_LARGE.into());
            }
            // Do not trust the central directory to bound a deflate stream.
            let mut data = Vec::with_capacity(size as usize);
            file.take(size + 1)
                .read_to_end(&mut data)
                .map_err(|_| BAD_ZIP)?;
            if data.len() as u64 != size || items.insert(name, data).is_some() {
                return Err(UNSAFE.into());
            }
        }
        let prefix = if items.contains_key("main.typ") {
            String::new()
        } else {
            let (dir, _) = items
                .keys()
                .next()
                .and_then(|s| s.split_once('/'))
                .ok_or(MISSING)?;
            format!("{dir}/")
        };
        let main = items.remove(&format!("{prefix}main.typ")).ok_or(MISSING)?;
        if total - main.len() as u64 > MAX_RESOURCES {
            return Err(TOO_LARGE.into());
        }
        std::str::from_utf8(&main).map_err(|_| BAD_TEXT)?;
        let mut assets = BTreeMap::new();
        let mut sources = 0;
        for (name, data) in items {
            let name = name.strip_prefix(&prefix).ok_or(MISSING)?;
            if name.to_ascii_lowercase().ends_with(".typ") {
                sources += data.len();
                if sources > MAX_SOURCE {
                    return Err(TOO_LARGE.into());
                }
            }
            assets.insert(
                name.into(),
                Asset {
                    bytes: Bytes::new(data),
                    source: OnceLock::new(),
                },
            );
        }
        Ok((
            Self {
                path: path.to_owned(),
                assets,
            },
            main,
        ))
    }

    pub fn names(&self) -> Vec<String> {
        self.assets.keys().cloned().collect()
    }

    fn get(&self, id: FileId) -> FileResult<&Asset> {
        if !matches!(id.root(), VirtualRoot::Project) {
            return Err(FileError::AccessDenied);
        }
        let key = id.vpath().get_without_slash();
        self.assets
            .get(key)
            .ok_or_else(|| FileError::NotFound(key.into()))
    }

    pub fn file(&self, id: FileId) -> FileResult<Bytes> {
        Ok(self.get(id)?.bytes.clone())
    }

    pub fn source(&self, id: FileId) -> FileResult<Source> {
        let resource = self.get(id)?;
        if !id
            .vpath()
            .extension()
            .is_some_and(|s| s.eq_ignore_ascii_case("typ"))
        {
            return Err(FileError::NotSource);
        }
        if let Some(source) = resource.source.get() {
            return Ok(source.clone());
        }
        let text = std::str::from_utf8(&resource.bytes).map_err(|_| FileError::InvalidUtf8)?;
        let text = text.strip_prefix('\u{feff}').unwrap_or(text);
        Ok(resource
            .source
            .get_or_init(|| Source::new(id, text.to_owned()))
            .clone())
    }

    /// Always use the current editor text, even when it has syntax errors.
    pub fn export(&self, text: &str) -> Result<Vec<u8>, zip::result::ZipError> {
        let mut zip = ZipWriter::new(Cursor::new(Vec::new()));
        let options = SimpleFileOptions::default()
            .compression_method(CompressionMethod::Deflated)
            .compression_level(Some(3));
        zip.start_file("main.typ", options)?;
        zip.write_all(text.as_bytes())?;
        for (name, item) in &self.assets {
            zip.start_file(name.as_str(), options)?;
            zip.write_all(&item.bytes)?;
        }
        Ok(zip.finish()?.into_inner())
    }
}
