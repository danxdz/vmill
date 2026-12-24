# VMill Git cleanup

Scope: this VMill folder only. No files were deleted or moved. No repository was initialized, staged, committed or pushed.

## Excluded from future Git additions

- Installed npm dependencies and Rust/frontend/Tauri generated output.
- CAD tessellation cache, imported CAM dossiers and WebView2 runtime profiles.
- Logs, temporary files, generated demo HTML and the local Vericut reference archive.
- Specific generated QA reports, screenshots and calibration CSV output.

Ignore rules preserve these local files, so existing imports and caches remain usable. Git ignore rules do not remove files that are already tracked in another checkout. Review tracked files there before removing anything from its index.

## Retained deliberately

- All source, tests, lockfiles, launch/configuration scripts and documentation.
- Native machine/project examples, CAD assets and QA input fixtures. Rust uses compile-time includes for some examples and fixtures.
- `qa/ctx400-native-example-audit.json`: despite its size and name, it is input to the native collision regression test.
- `web/` and older tests: browser tests are still invoked by `check.ps1`; historical UI tests require a separate relevance review before removal.
- Vendored Three.js/Manifold runtime assets, including WASM: these are needed for portable rendering and geometric operations.
- `topsolid-import.json`: currently a relative Tools Manager path used by the exporter.

## Before publishing

Review retained native examples, QA evidence and bundled third-party assets for project ownership, distribution permission and local data. Being required for a test does not establish permission to publish it. The cleanup is a Git hygiene change, not a licensing or publication review.

To review in the intended repository, use `git status --short --untracked-files=all`, `git status --short --ignored`, and `git ls-files -ci --exclude-standard`. Review paths individually before staging. Do not blanket-remove tests or CAD/JSON files.
