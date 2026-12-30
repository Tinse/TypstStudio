use super::*;
use std::time::Instant;

const INTRO: &str = include_str!("../../entry/src/main/resources/rawfile/intro.typ");
const REPORT: &str = include_str!("../../entry/src/main/resources/rawfile/report.typ");
const NOTE: &str = include_str!("../../entry/src/main/resources/rawfile/note.typ");

#[test]
fn examples_render_and_export() {
    POOL.install(|| {
        let mut studio = Editor::new();
        for text in [INTRO, REPORT, NOTE] {
            let (r, rgba) = studio.process(text, 1, 768, false, 480);
            assert!(r.error.is_none(), "{r:?}");
            assert_eq!(rgba.len(), r.width as usize * r.height as usize * 4);
            assert!(
                rgba.as_chunks::<4>()
                    .0
                    .iter()
                    .any(|p| p[0] < 120 && p[3] == 255)
            );
            let (status, pdf) = studio.process(text, 1, 768, true, 480);
            assert!(status.error.is_none() && status.reused, "{status:?}");
            assert!(pdf.starts_with(b"%PDF-"));
            assert!(pdf.windows(5).rev().take(24).any(|s| s == b"%%EOF"));
        }
    });
}

#[test]
fn layout_cache_diagnostics_and_recovery() {
    POOL.install(|| {
        let mut editor = Editor::new();
        let (r, first) = editor.process(INTRO, 1, 700, false, 0);
        assert_eq!(r.pages, 2, "{r:?}");
        let (r, last) = editor.process(INTRO, 99, 700, false, 0);
        assert!(r.reused && r.page == 2);
        assert_ne!(first, last);
        let (r, bytes) = editor.process("中🙂\n#unknownVar", 1, 700, true, 0);
        let err = r.error.unwrap();
        assert_eq!((err.line, err.column, err.start, err.end), (2, 2, 5, 15));
        assert!(bytes.is_empty());
        let (r, _) = editor.process("fixed", 2, 700, false, 0);
        assert!(!r.reused && r.page == 1 && r.error.is_none());
    });
}

#[test]
fn repeated_invalid_layout_reuses_diagnostics_until_source_or_context_changes() {
    POOL.install(|| {
        let mut editor = Editor::new();
        let bad = "]\n]";
        let (first, bytes) = editor.process(bad, 1, 400, false, 0);
        assert!(!first.reused && first.error.is_some() && bytes.is_empty());
        let inspect = Request {
            action: action::INSPECT,
            ..Default::default()
        };
        let (second, _) = inspect.run(&mut editor, bad);
        assert!(second.reused && second.error.is_some());
        assert_eq!(second.index.unwrap().issues.len(), 2);

        let (pdf, bytes) = editor.process(bad, 1, 0, true, 0);
        assert!(pdf.reused && pdf.error.is_some() && bytes.is_empty());
        let shifted = editor.layout(bad, 480);
        assert!(!shifted.reused && shifted.error.is_some());
        editor.complete("#hea", 4);
        let fixed = editor.layout("OK", 480);
        assert!(!fixed.reused && fixed.error.is_none());
        assert!(editor.index().issues.is_empty());

        let (invalid, _) = inspect.run(&mut editor, bad);
        assert!(!invalid.reused);
        editor.complete("New text", 0);
        let (valid, _) = inspect.run(&mut editor, "New text");
        assert!(!valid.reused && valid.error.is_none() && valid.pages == 1);
    });
}

#[test]
fn reading_main_reuses_utf8_storage_and_keeps_a_stable_snapshot() {
    use typst::World;
    let mut editor = Editor::new();
    editor.world.source.replace("中🙂");
    let before = editor.world.file(editor.world.main()).unwrap();
    assert_eq!(
        before.as_slice().as_ptr(),
        editor.world.source.text().as_ptr()
    );
    editor.world.source.replace("changed");
    let after = editor.world.file(editor.world.main()).unwrap();
    assert_eq!(before.as_slice(), "中🙂".as_bytes());
    assert_eq!(after.as_slice(), b"changed");
}

#[test]
fn virtual_files_and_render_budget() {
    POOL.install(|| {
        let mut editor = Editor::new();
        for input in [
            "#read(\"/etc/passwd\")",
            "#include \"other.typ\"",
            "#import \"@preview/foo:0.1.0\": *",
        ] {
            let (r, data) = editor.process(input, 1, 480, false, 0);
            assert!(r.error.is_some() && data.is_empty());
        }
        let (r, data) = editor.process(
            "#set page(width: 20cm, height: 150cm)\nHello",
            1,
            1920,
            false,
            0,
        );
        assert!(r.error.is_none() && r.height <= 2400 && data.len() < 13_000_000);
    });
}

#[test]
fn editing_only_checks_layout_and_allows_an_empty_draft() {
    POOL.install(|| {
        let mut e = Editor::new();
        for (source, pages) in [("", 1), (INTRO, 2), ("#pagebreak()\nagain", 2)] {
            let (r, data) = e.process(source, 7, 0, false, 480);
            assert!(r.error.is_none() && data.is_empty(), "{r:?}");
            assert_eq!(
                (r.pages, r.page, r.width, r.height, r.render_ms),
                (pages, pages, 0, 0, 0)
            );
            let (r, pixels) = e.process(source, 1, 640, false, 480);
            assert!(r.reused && r.width > 0 && !pixels.is_empty());
        }
        let (r, data) = e.process("#unknown", 1, 0, false, 480);
        assert!(r.error.is_some() && data.is_empty());
    });
}

#[test]
fn completer_handles_partial_typst_and_utf16_ranges() {
    POOL.install(|| {
        let mut editor = Editor::new();
        let text = "中🙂\n#hea";
        let r = editor.complete(text, text.encode_utf16().count());
        assert_eq!(r.position, Some(5), "{r:?}");
        let heading = r
            .suggestions
            .iter()
            .find(|v| v.label == "heading")
            .expect("heading");
        assert_eq!(heading.insert, "heading()");
        assert_eq!((heading.caret, heading.end), (8, 8));
        let r = editor.complete("#let myValue = 4\n#myV", 21);
        assert!(r.suggestions.iter().any(|s| s.label == "myValue"), "{r:?}");
        let (r, _) = editor.process("Hello", 1, 0, false, 0);
        assert!(r.error.is_none() && !r.reused);
    });
}

#[test]
fn clicks_and_source_cursor_map_between_pages() {
    POOL.install(|| {
        let mut editor = Editor::new();
        let text = "#set page(width: 200pt, height: 200pt, margin: 10pt)\nOne\n#pagebreak()\nTwo";
        let request = Request {
            page: 1,
            width: 480,
            action: 3,
            caret: text.len() as u32 - 1,
            ..Default::default()
        };
        let (r, data) = request.run(&mut editor, text);
        assert_eq!(r.page, 2, "{r:?}");
        assert!(!data.is_empty());
        let request = Request {
            page: 2,
            action: 4,
            x: 0.065,
            y: 0.07,
            ..Default::default()
        };
        let (r, data) = request.run(&mut editor, text);
        assert!(r.position.is_some_and(|p| p >= text.len() - 3), "{r:?}");
        assert!(r.reused && data.is_empty());
        assert!(editor.source_at(0, 0.0, 0.0).is_none());
        assert!(editor.source_at(1, f64::NAN, 0.0).is_none());
    });
}

#[test]
fn rejects_invalid_input_before_layout() {
    for bytes in [vec![0xf0, 0xff], vec![b'a'; MAX_SOURCE + 1]] {
        unsafe {
            let response = studio_run(
                bytes.as_ptr(),
                bytes.len(),
                Request::default(),
                std::ptr::null(),
                0,
            );
            let meta: serde_json::Value = serde_json::from_slice(std::slice::from_raw_parts(
                response.json,
                response.json_len,
            ))
            .unwrap();
            assert!(meta["error"]["message"].is_string());
            assert_eq!(response.bytes_len, 0);
            studio_free(response.json, response.json_len);
            studio_free(response.bytes, response.bytes_len);
        }
    }
}

#[test]
fn simultaneous_export_and_preview_return_their_own_document() {
    std::thread::scope(|scope| {
        for (input, pdf, pages) in [(REPORT, true, 1), (INTRO, false, 2), (NOTE, true, 1)] {
            scope.spawn(move || unsafe {
                let request = Request {
                    page: 1,
                    width: 480,
                    action: u32::from(pdf),
                    offset: 480,
                    ..Default::default()
                };
                let response =
                    studio_run(input.as_ptr(), input.len(), request, std::ptr::null(), 0);
                let meta: serde_json::Value = serde_json::from_slice(std::slice::from_raw_parts(
                    response.json,
                    response.json_len,
                ))
                .unwrap();
                assert_eq!(meta["pages"], pages, "{meta}");
                assert!(response.bytes_len > 0);
                assert_eq!(response.width == 0 && response.height == 0, pdf);
                if !pdf {
                    assert_eq!(
                        response.bytes_len,
                        response.width as usize * response.height as usize * 4
                    );
                }
                let bytes = std::slice::from_raw_parts(response.bytes, response.bytes_len);
                assert_eq!(bytes.starts_with(b"%PDF-"), pdf);
                studio_free(response.json, response.json_len);
                studio_free(response.bytes, response.bytes_len);
            });
        }
    });
}

#[test]
fn ffi_transfers_owned_buffers() {
    unsafe {
        let request = Request {
            page: 1,
            width: 420,
            offset: 480,
            ..Default::default()
        };
        let response = studio_run(INTRO.as_ptr(), INTRO.len(), request, std::ptr::null(), 0);
        let meta: serde_json::Value =
            serde_json::from_slice(std::slice::from_raw_parts(response.json, response.json_len))
                .unwrap();
        assert_eq!(meta["pages"], 2);
        assert_eq!(meta["width"], response.width);
        assert_eq!(meta["height"], response.height);
        assert!(response.bytes_len > 0);
        studio_free(response.json, response.json_len);
        studio_free(response.bytes, response.bytes_len);
    }
}

#[test]
fn memory_warning_can_be_followed_by_a_new_preview() {
    for action in [0, 5, 0] {
        let request = Request {
            action,
            page: 1,
            width: 480,
            ..Default::default()
        };
        let text = if action == 5 { "" } else { INTRO };
        unsafe {
            let out = studio_run(text.as_ptr(), text.len(), request, std::ptr::null(), 0);
            let meta: serde_json::Value =
                serde_json::from_slice(std::slice::from_raw_parts(out.json, out.json_len)).unwrap();
            assert!(meta["error"].is_null());
            assert_eq!(out.bytes_len == 0, action == 5);
            assert_eq!(meta["pages"], if action == 5 { 0 } else { 2 });
            studio_free(out.json, out.json_len);
            studio_free(out.bytes, out.bytes_len);
        }
    }
}

#[test]
fn index_uses_compiled_headings_and_utf16_source_locations() {
    POOL.install(|| {
        let mut e = Editor::new();
        let input = "中🙂\n= First\n#heading(outlined: false)[Hidden]\n#pagebreak()\n== Second";
        let request = Request {
            action: 6,
            ..Default::default()
        };
        let (r, data) = request.run(&mut e, input);
        assert!(data.is_empty() && r.error.is_none(), "{r:?}");
        let nav = r.index.unwrap();
        assert!(nav.issues.is_empty());
        assert_eq!(nav.sections.len(), 2, "{nav:?}");
        assert_eq!(nav.sections[0].start, Some(4), "{nav:?}");
        assert_eq!(nav.sections[0].title, "First");
        assert_eq!(nav.sections[1].page, 2);
        assert_eq!(nav.sections[1].level, 2);
        // Typst collects syntax errors together. Runtime evaluation can stop
        // after the first unknown variable even if there are several.
        let (r, _) = request.run(&mut e, "]\n]");
        let nav = r.index.unwrap();
        assert!(nav.sections.is_empty());
        assert_eq!(nav.issues.len(), 2, "{nav:?}");
        assert_eq!(nav.issues[1].line, 2);
        assert!(!nav.issues[0].warning);
        let (r, _) = request.run(&mut e, INTRO);
        let nav = r.index.unwrap();
        assert_eq!(nav.sections.len(), 3);
        assert!(nav.issues.is_empty());
    });
}

#[test]
fn navigation_limits_are_independent_of_document_length() {
    POOL.install(|| {
        let mut e = Editor::new();
        let request = Request {
            action: 6,
            ..Default::default()
        };
        let (r, _) = request.run(&mut e, &"= Chapter\n".repeat(257));
        let nav = r.index.unwrap();
        assert!(nav.more_sections && nav.sections.len() == 256);
        let (r, _) = request.run(&mut e, &"]\n".repeat(40));
        let nav = r.index.unwrap();
        assert!(nav.more_issues && nav.issues.len() == 32, "{nav:?}");
    });
}

#[test]
fn cache_observes_only_dates_used_by_the_document() {
    use time::{Duration, OffsetDateTime};
    use typst::World;
    POOL.install(|| {
        let mut e = Editor::new();
        let now = OffsetDateTime::UNIX_EPOCH + Duration::hours(15);
        e.world.begin(now, 480);
        assert!(e.world.is_current(now + Duration::days(7), 480));
        assert!(e.world.today(None).is_some());
        assert_eq!(e.world.validity(), Some([-28_800, 57_600]));
        assert!(e.world.is_current(now + Duration::minutes(59), 480));
        assert!(!e.world.is_current(now + Duration::hours(1), 480));
        assert!(!e.world.is_current(now - Duration::days(1), 480));
        assert!(!e.world.is_current(now, 0));
        let (r, _) = e.process(INTRO, 1, 0, false, 480);
        assert_eq!(r.validity, None);
        let source = "#datetime.today().display() #datetime.today(offset: -4).display()";
        for offset in [480, 240, 480] {
            let (r, _) = e.process(source, 1, 0, false, offset);
            assert!(r.error.is_none(), "{r:?}");
            let [start, end] = r
                .validity
                .expect("both dates tracked after incremental compilation");
            assert!((start..end).contains(&OffsetDateTime::now_utc().unix_timestamp()));
            if offset == 480 {
                assert!(end - start <= 12 * 3600);
            }
        }
    });
}

#[test]
#[ignore]
fn timings() {
    POOL.install(|| {
        let start = Instant::now();
        let mut e = Editor::new();
        let (r, _) = e.process(INTRO, 1, 960, false, 480);
        assert!(r.error.is_none());
        println!("cold {} ms, {r:?}", start.elapsed().as_millis());
        for pages in [1, 10, 50] {
            let base = (0..pages)
                .map(|i| format!("= Section {i}\n#lorem(150)\n$ x^2 + y^2 = z^2 $\n"))
                .collect::<Vec<_>>()
                .join("#pagebreak()\n");
            let mut times = vec![];
            let mut checks = vec![];
            for n in 0..=20 {
                let text = format!("{base}\nEdit {n}");
                let begin = Instant::now();
                let (r, bytes) = e.process(&text, pages, 960, false, 480);
                assert!(
                    r.error.is_none() && r.pages == pages && !bytes.is_empty(),
                    "{r:?}"
                );
                if n > 0 {
                    times.push(begin.elapsed().as_micros());
                }
                let edit = format!("{base}\nEdit {n} updated");
                let begin = Instant::now();
                let (r, bytes) = e.process(&edit, pages, 0, false, 480);
                assert!(r.error.is_none() && r.pages == pages && bytes.is_empty(), "{r:?}");
                if n > 0 {
                    checks.push(begin.elapsed().as_micros());
                }
            }
            times.sort();
            checks.sort();
            println!(
                "{pages} page(s), 20 edits: with preview p50={} us, p95={} us, edit-only p50={} us, p95={} us",
                times[9], times[18], checks[9], checks[18]
            );
            let (r, bytes) = e.process(&format!("{base}\nEdit 20 updated"), 1, 960, true, 480);
            assert!(r.reused && r.error.is_none());
            println!("PDF {} ms, {} bytes", r.render_ms, bytes.len());
        }
    });
}
