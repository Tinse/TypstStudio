//! Local Typst document engine for HarmonyOS.
mod editor;
mod ide;
mod navigation;
mod project;
#[cfg(test)]
mod tests;
mod world;

use editor::{Editor, Report};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::sync::{LazyLock, Mutex};

// A fixed pool keeps layout off both ArkUI and the small N-API worker stack.
static POOL: LazyLock<rayon::ThreadPool> = LazyLock::new(|| {
    rayon::ThreadPoolBuilder::new()
        .num_threads(2)
        .stack_size(12 * 1024 * 1024)
        .thread_name(|i| format!("typst-{i}"))
        .build()
        .expect("layout workers")
});
static EDITOR: Mutex<Option<Editor>> = Mutex::new(None);
// Queue concurrent PDF/preview callers before entering Rayon. A worker blocked
// on EDITOR could otherwise starve layout tasks spawned by the other worker.
static QUEUE: Mutex<()> = Mutex::new(());

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct Request {
    page: u32,
    width: u32,
    action: u32,
    offset: i32,
    caret: u32,
    x: f64,
    y: f64,
}

impl Request {
    fn with_project(self, editor: &mut Editor, text: &str, path: &str) -> (Report, Vec<u8>) {
        let current = editor
            .world
            .project
            .as_ref()
            .map_or("", |p| p.path.as_str());
        if self.action == 7 && path.is_empty() {
            return (Report::failed("请选择工程 ZIP"), Vec::new());
        }
        if self.action == 7 || current != path {
            editor.document = None;
            editor.issues.clear();
            editor.more_issues = false;
            editor.world.project = None;
            // Resources are immutable and paths are unique per import. A switch
            // must invalidate layout even if both main files are byte-identical.
            if !path.is_empty() {
                match project::Project::load(path) {
                    Ok((project, main)) => {
                        editor.world.project = Some(project);
                        if self.action == 7 {
                            return (Report::default(), main);
                        }
                    }
                    Err(message) => return (Report::failed(&message), Vec::new()),
                }
            }
        }
        if self.action == 8 {
            if let Some(project) = &editor.world.project
                && let Ok(data) = project.export(text)
            {
                return (Report::default(), data);
            }
            return (Report::failed("无法生成工程 ZIP"), Vec::new());
        }
        self.run(editor, text)
    }

    // Keep these operations in sync with Operation in Typesetter.ets.
    fn run(self, editor: &mut Editor, text: &str) -> (Report, Vec<u8>) {
        let page = self.page as usize;
        let caret = self.caret as usize;
        match self.action {
            0 | 1 => editor.process(text, page, self.width, self.action == 1, self.offset),
            2 => (editor.complete(text, caret), Vec::new()),
            6 => {
                let (mut report, _) = editor.process(text, page, 0, false, self.offset);
                report.index = Some(editor.index());
                (report, Vec::new())
            }
            3 | 4 => {
                let (mut report, _) = editor.process(text, page, 0, false, self.offset);
                if report.error.is_some() {
                    return (report, Vec::new());
                }
                if self.action == 3 {
                    let selected = editor.page_for_cursor(caret).unwrap_or(page);
                    let (mut out, pixels) =
                        editor.process(text, selected, self.width, false, self.offset);
                    out.layout_ms += report.layout_ms;
                    out.reused = report.reused;
                    (out, pixels)
                } else {
                    report.position = editor.source_at(page, self.x, self.y);
                    (report, Vec::new())
                }
            }
            _ => (Report::failed("不支持的操作"), Vec::new()),
        }
    }
}

#[repr(C)]
pub struct Response {
    json: *mut u8,
    json_len: usize,
    bytes: *mut u8,
    bytes_len: usize,
    width: u32,
    height: u32,
}

fn response(report: Report, bytes: Vec<u8>) -> Response {
    let json = serde_json::to_vec(&report)
        .expect("serialize report")
        .into_boxed_slice();
    let bytes = bytes.into_boxed_slice();
    Response {
        width: report.width,
        height: report.height,
        json_len: json.len(),
        json: Box::into_raw(json).cast(),
        bytes_len: bytes.len(),
        bytes: Box::into_raw(bytes).cast(),
    }
}

/// # Safety
/// The caller supplies valid readable buffers for the call's lifetime.
/// The optional archive path comes from app-private draft storage, not Typst.
/// Each returned allocation must be passed to studio_free exactly once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn studio_run(
    data: *const u8,
    len: usize,
    request: Request,
    archive: *const u8,
    archive_len: usize,
) -> Response {
    if data.is_null() || len > editor::MAX_SOURCE {
        return response(Report::failed("请输入不超过 2 MiB 的 UTF-8 文稿"), vec![]);
    }
    let Ok(text) = std::str::from_utf8(unsafe { std::slice::from_raw_parts(data, len) }) else {
        return response(Report::failed("源文件编码无效"), vec![]);
    };
    let path = if archive_len == 0 {
        ""
    } else if archive.is_null() || archive_len > 4096 {
        return response(Report::failed("工程位置无效"), vec![]);
    } else {
        let bytes = unsafe { std::slice::from_raw_parts(archive, archive_len) };
        let Ok(path) = std::str::from_utf8(bytes) else {
            return response(Report::failed("工程位置无效"), vec![]);
        };
        path
    };
    let _turn = QUEUE.lock().unwrap_or_else(|poison| poison.into_inner());
    let result = catch_unwind(AssertUnwindSafe(|| {
        POOL.install(|| {
            let mut guard = EDITOR.lock().unwrap_or_else(|poison| poison.into_inner());
            if request.action == 5 {
                // Memory warning. All writes are owned by ArkTS. The next
                // request can re-create the font book and the current layout.
                *guard = None;
                typst::comemo::evict(0);
                return (Report::default(), Vec::new());
            }
            request.with_project(guard.get_or_insert_with(Editor::new), text, path)
        })
    }));
    match result {
        Ok((report, bytes)) => response(report, bytes),
        Err(_) => {
            *EDITOR.lock().unwrap_or_else(|e| e.into_inner()) = None;
            response(Report::failed("排版引擎异常，修改后可重试"), vec![])
        }
    }
}

/// # Safety
/// The pointer and length must come from the same unfreed studio_run allocation.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn studio_free(data: *mut u8, len: usize) {
    if !data.is_null() {
        drop(unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(data, len)) });
    }
}
