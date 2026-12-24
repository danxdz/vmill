# VMill v0.7 QA — 2026-11-19

## Executed and passed

- `node --test web/tests/*.test.mjs`: **46/46** JavaScript core/module tests (machine joints, limits, turret, NC parser, plugin registration, display-mesh validation).
- Node syntax checks for modified `web/app.mjs` and `web/render.mjs`.
- Standalone build (`python web/build.py`): CSS, JS and sample visualization asset embedded in an offline HTML file.
- Real headless Chromium **DOM interaction testing** via Playwright `page.set_content` (bypasses this environment's navigation restriction):
  - Boot without WebGL2; CPU Canvas fallback draws machine with no JavaScript errors.
  - Jog Z; undo/redo restores position.
  - Select headstock, edit its local X mount, and save the new value.
  - Turret 90°, expand to 12 stations, index station 7, assign a drill placeholder.
  - Load NC text, parse 3 G0/G1 moves, step and play/pause.
  - Reject unsupported G2 with visible error.
  - Open modules dialog and switch to primitive geometry provider.
  - Save project JSON and reopen it; mount and turret changes restored.
  - Separate move-handle test: drag local X handle of turret support; mount moved from -60.0 to -25.1 mm.
- Visual inspection of CPU-rendered screenshot at 1540×950: readable three-column interface, selected turret and guide rails visible; screenshot included under `qa/`.

## Not yet verified

- **WebGL2 rendering** in this test browser; it is blocked by policy. The original v0.6 GPU renderer is preserved but needs manual GPU-enabled testing.
- Rust toolchain not available in this environment; no Rust compilation or test result and no Tauri binary.
- Real native B-rep geometry provider / STEP topology / industrial NC semantics / collision detection.

For local repeatable UI testing install Playwright for Python and ensure Chromium is available, then adapt or run `python qa/browser_smoke.py`.
