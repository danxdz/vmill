# VMill Studio v0.7 — usable lathe editor and motion preview

An **offline browser application** for editing a conceptual two-axis slant-bed lathe. No installation or internet is required for the standalone demo. This release uses the lathe model and module contracts from v0.6, with a redesigned and exercised UI. It is **not** machine-ready CAM.

## Quick start

- Open `web/vmill-v07.html` in Chrome or Edge. Its CSS, JS and sample `.vmesh` are embedded.
- Select a machine component at left. Edit **Position XYZ** and **Rotation XYZ** in the right inspector, or turn on **Move** to drag the colored handles.
- Jog **Z** along the spindle and **X Ø** along the slant (diameter-programmed).
- Select **Indexed turret** to change its angle (0–180°), station count (6/8/10/12), active station and station placeholder type.
- Click **NC editor**, load example or a `.nc`/`.tap`/`.txt` file, then **Validate & load**. Play, step, pause and scrub its G0/G1 X/Z moves.
- **Open / Save project** use JSON; edits, display-mesh assets, module selection and NC editor source are preserved. Undo/redo supports part edits, jog, and turret configuration changes.
- **Modules** switches display geometry providers between schematic components and converted STEP display meshes. The shape remains a **triangle mesh**, not a full B-rep.

If WebGL2 is available, the app uses a depth-tested WebGL renderer. Otherwise it uses a lower-detail **CPU Canvas2D 3D fallback**, so the controls and motion preview remain available.

## Native Rust workspace

The package includes the prior v0.6 **Rust source workspace** for core transforms, joints, plugin traits, OBJ geometry and G0/G1 motion, plus a CLI example. **It is not yet connected to the browser editor, and the Rust crates were not compiled in this release**. On a machine with a Rust toolchain:

```sh
cargo test --workspace
cargo run -p vmill-cli
```

The standalone UI is JavaScript, not a finished Tauri binary. For development from sources:

```sh
cd web
node --test tests/*.test.mjs
python build.py
```

Open `web/vmill-v07.html`; or serve `web/index.html` through a local web server for module-based development. To convert STEP to display mesh, see `web/step_to_vmesh.py` (requires a supported Python OpenCascade environment).

## Boundaries

- Only simulation-only G0/G1 X/Z paths; uses a **station reference point**, not a calibrated tool cutting tip.
- Unsupported NC is rejected instead of silently interpreted (no production FANUC/Siemens dialects, G2/G3, canned cycles, synchronization, compensation, G96/G97, or postprocessor).
- The machine dimensions are editable **schematic geometry**, not an accurate CTX400E digital twin. No collision checking, material removal or machine communication.
- Real B-rep provider and Rust-to-UI integration remain future milestones. Do not run the generated/previewed motion directly on a CNC machine without independent machine-specific validation.

No existing GitHub repositories were edited or deployed. See `QA-REPORT.md` for executed verification.


## Recovered controller and stock workflow

The maintained desktop now includes the recovered native Rust NC engine, bounded Siemens-style source expansion, controller setup/project persistence and a worker stock prototype. Open Simulate → Controller NC. See [recovery guide](docs/RECOVERY.md), [verification](docs/RECOVERY-QA.md), and the controller setup examples in `examples/`. Full native controller/machine mapping and the StepMill profile generator remain pending.
