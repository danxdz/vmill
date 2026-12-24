# VMill — Complete reconstructed source (Machine Builder v0.13 beta3 + Docs v0.14b)

**Full source ZIP; not an update patch and not a precompiled installer.** Reconstructed from the VMill v0.7 full source archive plus all available v0.8→v0.14b updates, applying known Cargo workspace changes. It is a standalone workspace: extract to a **new folder**, not over the old copy.

## Windows quick start

1. Extract the entire ZIP into e.g. `C:\works\VMill-Fresh\` (one folder containing `Cargo.toml`, `apps`, `crates` and `plugins`).
2. Double-click **`START-VMILL.cmd`**. Requires Node.js/npm, Rust/Cargo, the Windows desktop build prerequisites, and Microsoft Edge WebView2 Runtime. First start runs `npm install` if needed. No PowerShell execution-policy changes required.
3. For **interactive offline 3D documentation independently of the desktop window**, double-click **`OPEN-3D-DOCS.cmd`**. It builds `VMill-Docs-Demo.html` using local Three.js and opens it in your default browser. The example is illustrative, not production machining data.
4. To run targeted checks on this clean source, double-click `VERIFY-VMILL.cmd`. It runs current contract tests, TypeScript/Vite, then targeted Cargo tests. Do not repeatedly run unchanged tests if already passing.
5. If Tauri fails with WebView2 error `0x8000FFFF` or `0x800700AA`, double-click `DIAGNOSE-WEBVIEW2.cmd` for **read-only** diagnostics. A clean project does **not** necessarily fix Windows' WebView2 runtime/profile problem.

### Your machine projects

Your existing **saved machine/project JSON, imported private STEP assets, and local custom edits are not inside this archive**. Do not delete the old VMill folder. Open/import your exported project JSON in the new VMill only after verifying that the new app works. Back it up first. No data migration or server change is performed.

### What's included

- Complete Rust workspace (`crates/`, `plugins/`, `apps/vmill-cli`) and Tauri desktop machine builder (`apps/desktop`), with lathe turret/head and mill XYZ/XYZ+A profiles, generic machine graph, STEP bridge, component kits, fixed mates and 3D UI.
- VMill Docs 0.14b offline HTML generator with free camera, studio reflections and operator OP navigation. Generated HTML is **not included**; `OPEN-3D-DOCS.cmd` builds it when npm dependencies are installed.
- Original standalone browser prototype and historical QA examples (`web/`, `qa/`, `examples/`). Those historical files do not describe the current desktop release.
- No `node_modules`, Rust `target`, cached WebView2 profiles, build outputs, or private operator project data.

### Validation, provenance and limits

- All patch payloads matched their SHA256 manifests; reconstructed patches had **zero** source-baseline mismatches after accounting for the v0.12e test file which the historical installer omitted.
- Current source-level tests completed here: **14 builder contracts, 12 compact UI contracts, 12 Docs tests**. JS syntax checks passed.
- **Windows cargo build, TypeScript/Vite compile, WebView2 startup and visual 3D fidelity were NOT run in this reconstruction environment.** Previous successful Windows output applies to an earlier incremental installation, not automatically to this fresh folder.
- Historical v0.11/v0.12 source-snapshot tests remain for reference; some were designed for older UI strings and should not be used as the current release gate.
- Tauri `productName`/desktop package report `0.9.0` as inherited metadata; "v0.14b" names the Docs/source update series, not a fully bumped installer release.
- STEP meshes are tessellated visualization; OP/CAM values must come from validated manufacturing data. Sample OP10 data must not be used to machine parts.
- Local HTML can run even if WebView2 prevents the Tauri window from launching.

### Manual commands

```powershell
cd apps\desktop
npm install
npm run build
npm run tauri dev
# Interactive offline docs:
node docs\build.mjs --input docs\examples\op10-demo.json --out ..\..\VMill-Docs-Demo.html
```

This is a user-authorized VMill source reconstruction. No `danxdz/vmill`, PartVeo or other repository was modified. PartVeo served as a read-only reference for camera and rendering design.
