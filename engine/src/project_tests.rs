use super::*;
use crate::{POOL, Request, editor::Editor};
use typst::World;

fn pack(items: &[(&str, &[u8])]) -> Vec<u8> {
    let mut zip = ZipWriter::new(Cursor::new(Vec::new()));
    for (name, data) in items {
        zip.start_file(
            *name,
            SimpleFileOptions::default().compression_method(CompressionMethod::Deflated),
        )
        .unwrap();
        zip.write_all(data).unwrap();
    }
    zip.finish().unwrap().into_inner()
}

fn open(input: Vec<u8>) -> Result<(Project, Vec<u8>), String> {
    Project::decode("in-memory", Cursor::new(input))
}

#[test]
fn bundled_example_renders_includes_image_and_csv() {
    POOL.install(|| {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../docs/MemoryStudy.zip");
        let mut editor = Editor::new();
        let (info, bytes) = Request {
            action: 7,
            ..Default::default()
        }
        .with_project(&mut editor, "", path);
        assert!(info.error.is_none(), "{info:?}");
        let main = std::str::from_utf8(&bytes).unwrap();
        let request = Request {
            width: 768,
            page: 1,
            ..Default::default()
        };
        let (info, pixels) = request.with_project(&mut editor, main, path);
        assert!(info.error.is_none(), "{info:?}");
        assert_eq!(info.pages, 2, "{info:?}");
        assert!(!pixels.is_empty());
        let (index, _) = Request {
            action: 6,
            ..request
        }
        .with_project(&mut editor, main, path);
        assert!(index.reused);
        let index = index.index.unwrap();
        assert_eq!(
            index.resources,
            ["art/mark.svg", "chapters/log.typ", "data/pages.csv"]
        );
        assert_eq!(index.sections.len(), 2);
        assert!(index.sections[0].start.is_some());
        assert!(index.sections[1].start.is_none());
        assert_eq!(index.sections[1].page, 2);
        let (info, pdf) = Request {
            action: 1,
            ..request
        }
        .with_project(&mut editor, main, path);
        assert!(info.reused && pdf.starts_with(b"%PDF-"));
        let (info, _) = request.with_project(&mut editor, main, "");
        assert!(info.error.is_some() && !info.reused);
        assert!(editor.world.project.is_none());
        let (info, _) = request.with_project(&mut editor, main, path);
        assert!(info.error.is_none() && !info.reused, "{info:?}");
    });
}

#[test]
fn project_export_retains_exact_assets_and_latest_unsaved_text() {
    POOL.install(|| {
        let data = pack(&[
            ("笔记/main.typ", b"Version 1"),
            ("笔记/引用/段落.typ", "第一段\n".as_bytes()),
            ("笔记/dataset.csv", b"score,day\r\n1,2\r\n"),
        ]);
        let (project, original) = open(data).unwrap();
        assert_eq!(original, b"Version 1");
        let mut editor = Editor::new();
        editor.world.project = Some(project);
        let changed = "#include \"引用/段落.typ\"\n#invalidForNow";
        let request = Request {
            action: 8,
            ..Default::default()
        };
        let (report, output) = request.with_project(&mut editor, changed, "in-memory");
        assert!(report.error.is_none(), "{report:?}");
        let (saved, main) = open(output).unwrap();
        assert_eq!(main, changed.as_bytes());
        let original = editor.world.project.as_ref().unwrap();
        assert_eq!(saved.names(), original.names());
        for (path, file) in &saved.assets {
            assert_eq!(original.assets[path].bytes, file.bytes);
        }
        let (report, _) = editor.process("#include \"引用/段落.typ\"", 1, 0, false, 0);
        assert!(report.error.is_none(), "{report:?}");
    });
}

#[test]
fn different_projects_invalidate_layout_for_identical_main_text() {
    POOL.install(|| {
        let mut editor = Editor::new();
        let main = "#include \"item.typ\"";
        let request = Request {
            page: 1,
            width: 480,
            ..Default::default()
        };
        let path =
            std::env::temp_dir().join(format!("typst-studio-test-{}.zip", std::process::id()));
        let mut file = File::create_new(&path).unwrap();
        file.write_all(&pack(&[
            ("main.typ", main.as_bytes()),
            ("item.typ", b"One\n#pagebreak()\nTwo"),
        ]))
        .unwrap();
        drop(file);
        let (first, _) =
            open(pack(&[("main.typ", main.as_bytes()), ("item.typ", b"One")])).unwrap();
        editor.world.project = Some(first);
        let (one, _) = request.with_project(&mut editor, main, "in-memory");
        let unknown = Request {
            action: u32::MAX,
            ..request
        };
        let (invalid, _) = unknown.with_project(&mut editor, main, path.to_str().unwrap());
        assert_eq!(invalid.error.unwrap().message, "不支持的操作");
        assert!(
            request
                .with_project(&mut editor, main, "in-memory")
                .0
                .reused
        );
        let (two, _) = request.with_project(&mut editor, main, path.to_str().unwrap());
        std::fs::remove_file(path).unwrap();
        assert_eq!(one.pages, 1);
        assert_eq!(two.pages, 2);
        assert!(!two.reused);
    });
}

#[test]
fn child_errors_do_not_select_range_in_main_and_files_are_isolated() {
    POOL.install(|| {
        let (project, _) =
            open(pack(&[("main.typ", b""), ("bad.typ", b"\n#undefinedName")])).unwrap();
        let mut editor = Editor::new();
        editor.world.project = Some(project);
        let (info, _) = editor.process("#include \"bad.typ\"", 1, 0, false, 0);
        let error = info.error.unwrap();
        assert!(error.message.contains("bad.typ:2:2"), "{error:?}");
        assert_eq!((error.line, error.start, error.end), (0, 0, 0));
        let other = typst::syntax::RootedPath::new(
            VirtualRoot::Package("@preview/foo:0.1.0".parse().unwrap()),
            VirtualPath::new("bad.typ").unwrap(),
        )
        .intern();
        assert!(editor.world.file(other).is_err());
        for input in [
            "#read(\"/data/storage/el2/base/files/drafts/.last\")",
            "#include \"../bad.typ\"",
            "#import \"@preview/foo:0.1.0\": *",
        ] {
            let (info, data) = editor.process(input, 1, 400, false, 0);
            assert!(info.error.is_some() && data.is_empty(), "{info:?}");
        }
    });
}

#[test]
fn invalid_or_oversize_projects_are_rejected_without_extraction() {
    for path in [
        "../main.typ",
        "/main.typ",
        "C:/note.typ",
        "a//b.typ",
        "",
        "a/./b.typ",
        "a\\b.typ",
        "a/../b.typ",
        "test/./.typ",
        "a\u{202e}b.png",
        "a/\n/b.txt",
    ] {
        assert!(!normal_path(path), "{path}");
    }
    assert!(open(b"Not a project".to_vec()).is_err());
    assert!(open(pack(&[("plain.typ", b"text")])).is_err());
    assert!(open(pack(&[("main.typ", &[0xff, 0xf0])])).is_err());
    assert!(open(pack(&[("main.typ", b""), ("file.bin", b"bad")])).is_err());
    assert!(open(pack(&[("main.typ", &vec![b'x'; MAX_SOURCE + 1])])).is_err());
    assert!(
        open(pack(&[
            ("main.typ", b""),
            ("fig.png", &vec![0; MAX_RESOURCES as usize + 1])
        ]))
        .is_err()
    );
    let names = (0..MAX_ENTRIES)
        .map(|n| format!("item-{n}.txt"))
        .collect::<Vec<_>>();
    let mut many = vec![("main.typ", &b""[..])];
    many.extend(names.iter().map(|name| (name.as_str(), &b""[..])));
    assert!(matches!(open(pack(&many)), Err(msg) if msg.contains("128")));
}

#[test]
fn valid_bibliography_style_survives_the_xml_dependency_update() {
    POOL.install(|| {
        let text = r#"A reference @sample.
#bibliography("refs.bib", style: "style.csl")"#;
        let style =
            br#"<style xmlns="http://purl.org/net/xbiblio/csl" class="in-text" version="1.0">
          <info><title>Studio test</title><id>urn:studio:example</id>
          <updated>2026-01-01T00:00:00+00:00</updated></info>
          <citation><layout><text variable="title"/></layout></citation>
          <bibliography><layout><text variable="title"/></layout></bibliography>
        </style>"#;
        let (project, _) = open(pack(&[
            ("main.typ", text.as_bytes()),
            (
                "refs.bib",
                b"@book{sample, title={An example}, author={Doe, Jane}, year={2025}}",
            ),
            ("style.csl", style),
        ]))
        .unwrap();
        let mut editor = Editor::new();
        editor.world.project = Some(project);
        let (r, pixels) = editor.process(text, 1, 480, false, 0);
        assert!(r.error.is_none() && !pixels.is_empty(), "{r:?}");
        let (r, bytes) = editor.process(text, 1, 0, true, 0);
        assert!(
            r.error.is_none() && r.reused && bytes.starts_with(b"%PDF-"),
            "{r:?}"
        );
    });
}

#[test]
fn mismatched_header_names_are_rejected() {
    let mut zip = pack(&[("main.typ", b"Text"), ("data.csv", b"1,2")]);
    // An inconsistent local filename must not be hidden by the directory.
    let first = zip.windows(8).position(|s| s == b"data.csv").unwrap();
    zip[first..first + 8].copy_from_slice(b"test.csv");
    assert!(matches!(open(zip), Err(msg) if msg == UNSAFE));
}

#[test]
fn rejects_links_corrupt_entries_and_duplicate_names() {
    let options = SimpleFileOptions::default().compression_method(CompressionMethod::Stored);
    let mut links = ZipWriter::new(Cursor::new(Vec::new()));
    links.start_file("main.typ", options).unwrap();
    links.write_all(b"content").unwrap();
    links.add_symlink("alias.typ", "main.typ", options).unwrap();
    assert!(open(links.finish().unwrap().into_inner()).is_err());

    let mut stored = ZipWriter::new(Cursor::new(Vec::new()));
    stored.start_file("main.typ", options).unwrap();
    stored.write_all(b"known-good-body").unwrap();
    let mut broken = stored.finish().unwrap().into_inner();
    let index = broken
        .windows(15)
        .position(|s| s == b"known-good-body")
        .unwrap();
    broken[index] ^= 1;
    assert!(open(broken).is_err());

    // Use two different names in the writer, which would itself reject
    // duplicates. Model ambiguous input from another ZIP implementation.
    let mut names = pack(&[("main.typ", b""), ("a.typ", b"one"), ("b.typ", b"two")]);
    while let Some(pos) = names.windows(5).position(|s| s == b"b.typ") {
        names[pos] = b'a';
    }
    assert!(open(names).is_err());
}

#[test]
fn native_project_request_recovers_after_memory_pressure() {
    let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../docs/MemoryStudy.zip");
    let invoke = |text: &str, action: u32| {
        let request = Request {
            page: 1,
            action,
            ..Default::default()
        };
        unsafe {
            let raw = crate::studio_run(
                text.as_ptr(),
                text.len(),
                request,
                path.as_ptr(),
                path.len(),
            );
            let meta: serde_json::Value =
                serde_json::from_slice(std::slice::from_raw_parts(raw.json, raw.json_len)).unwrap();
            let bytes = std::slice::from_raw_parts(raw.bytes, raw.bytes_len).to_vec();
            crate::studio_free(raw.json, raw.json_len);
            crate::studio_free(raw.bytes, raw.bytes_len);
            assert!(meta["error"].is_null(), "{meta}");
            (meta, bytes)
        }
    };
    let (_, main) = invoke("", 7);
    assert_eq!(main, include_bytes!("../../docs/example/main.typ"));
    let text = std::str::from_utf8(&main).unwrap();
    invoke("", 5);
    let (report, _) = invoke(text, 6);
    assert_eq!(report["pages"], 2);
    assert_eq!(report["index"]["resources"].as_array().unwrap().len(), 3);
    let changed = format!("// Project round trip\n{text}");
    let (_, data) = invoke(&changed, 8);
    let (project, updated) = open(data).unwrap();
    assert_eq!(project.assets.len(), 3);
    assert_eq!(changed.as_bytes(), updated);
}
