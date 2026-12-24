# Dedicated Rust stock core

The active desktop milling example uses `crates/vmill-stock`. The frontend no longer starts the JavaScript heightfield worker. That implementation remains an offline reference for comparison; it is not a fallback or a second app renderer.

## First supported geometry

Fixed +Z finite flat-cylinder cutters, translating through an axis-aligned rectangular blank. Stock is stored as tiled Z dexels: flat regions remain uniform, mixed tiles allocate double-precision heights, and columns with cavities store multiple retained solid intervals. A finite cutter can remove an internal interval without erasing the roof. This is a geometric capability, not a check that a physical holder can reach the cavity.

The core accepts continuous line sweeps and explicit XY/helical arc primitives. Arc subdivision is controlled by geometric sagitta, independent of feed and display refresh. Model coordinates and volume calculations use f64; exported display positions use f32. It supports cancellation, reset and deterministic seek. It does not interpret NC, control a machine, check holders/collisions, or support turning and arbitrary cutter orientation yet.

## Accuracy

Grid spacing is not an overall dimensional accuracy claim. Completed single-channel XYZ programs with unit axis scaling and no cutter-compensation transitions now supply resolved line and G17 arc/helix primitives from the controller planner. Work offsets and tool-tip length are applied before stock sweeps. Arc sagitta is bounded by `min(0.005 mm, cell * 0.1)`, reported in the packet and stock tooltip. Subdivision is anchored to the entire primitive, so refresh boundaries and feed changes do not alter its geometric path. Timing follows the controller trace; this does not add acceleration or PLC validation.

Compensated, scaled, incomplete and unsupported paths retain the previous sampled fallback and report an unknown source-path tolerance. Native turning and tilted cutters remain unsupported. Machine/stock-frame binding is still required before enabling live removal on additional profiles.

Tests compare facing and circular cut volumes against analytic geometry, oriented mesh volume against dexel volume, and randomized finite line sweeps against independent per-column calculations across tile boundaries. Ramps, multiple intervals, through holes, partial playback, reset and cancellation are covered. These tests establish behavior for the tested geometry; they are not production metrology certification.

## Desktop integration

The stock service owns its own sessions and lock. Removal never holds the machine-motion state lock. Replacing/cancelling a job sets an atomic cancellation token; stale session IDs cannot replace newer jobs. Calculations run on blocking worker threads. Geometry is returned as version-2 binary tile deltas, avoiding JSON arrays of vertices. Only actual material changes invalidate a tile and its boundary neighbours. Initial configuration, reset and recovery after a failed transfer send a complete tile baseline; subsequent packets replace changed tiles, including empty geometry for removed tiles. The UI coalesces seek requests and ignores responses from superseded sessions.

The current stock/finished toggle and resolution options are preserved. At the experimental 0.01 mm setting, live stock remains explicitly labeled 0.05 mm; the finished calculation uses the actual 0.01 mm grid. Changing resolution or mode cancels an active job.

## Measured example

`cargo run -p vmill-stock --bin stock-bench -- imports/material-example-samples.json 0.01`

The existing 80 x 60 x 20 mm example at 0.01 mm completed in 10.26 s (9.78 s cutting), retaining about 15.1 MB of stock data and generating 212840 triangles. The previous JavaScript dense-grid run took 34.12 s. These are offline computation measurements, excluding binary transfer, browser normals and GPU drawing. Allocated stock bytes are not peak process RSS. The returned removed volume was 50663.68860096745 mm3; it agrees with the prior sampled result within 0.0001 mm3, not with an independent exact CAD result.

The crate is compiled with optimization in desktop development/test profiles as well as release. No external installation or TopSolid add-in is required. Native CAM turning still has no removal support from this change.

## Shared UI and incremental meshing

Stock controls now occupy the same viewport-toolbar location for all profiles. Native cylinder stock uses the same solid/translucent setting and green appearance. Grid controls are enabled where a calculation is available. Unsupported live turning/tilted-tool or unmapped stock-frame cases state the limitation. The offline XYZ check is preserved under Stock settings, uses the same Rust engine, and requires stock-relative samples; it is not a validated machine-removal adapter. The old JavaScript stock worker is no longer imported into the application bundle.

Mesh tiles are cached between seeks. A sweep invalidates its affected tiles and their four neighbours, because boundary walls depend on adjacent material. Reset invalidates every tile. Tests compare cached geometry and retained volume against a full rebuild after boundary cuts, internal intervals and reset. The browser uses flat surface shading without rebuilding all vertex normals. Unchanged tiles retain their identity; adjacent tiles are grouped into at most 128 render regions to avoid thousands of scene objects at 0.01 mm. Only affected regions rebuild their GPU buffers. Shared stock material avoids per-tile material allocations.

Manual streaming benchmark using the saved milling controller samples, 221 seeks across the complete program:

| Grid | Full rebuild total | Cached total | Full rebuild mesh | Cached mesh |
| --- | --- | --- | --- | --- |
| 0.15 mm | 2.434 s | 2.437 s | 2.022 s | 1.911 s |
| 0.05 mm | 14.175 s | 10.846 s | 12.160 s | 8.639 s |

This is CPU timing, excluding IPC and GPU display. At 0.15 mm the total improvement was negligible; at 0.05 mm total work decreased about 23%. Fast playback still coalesces display requests to the latest simulation time, but all intervening cutting samples are processed. Grid stair-stepping remains an approximation, and this change does not add dimensional-accuracy guarantees.

Run the optional streaming benchmark with `cargo test -p vmill-stock streaming_mesh_benchmark -- --ignored --nocapture`; set `VMILL_STOCK_BENCH_CELL=0.05` for the fine live grid.

## Direct primitives and tile deltas (latest)

The controller captures resolved planner geometry and actual motion start/end times instead of recovering arcs from samples. The active milling example passes these primitives through the shared stock service. The offline XYZ check continues to accept sampled inputs; it does not invent arcs from those samples.

Correctness checks cover tile-delta reconstruction, no-op cuts emitting no geometry, rewind re-emitting a full baseline, binary packet validation, retained render-region identities, direct helix geometry at different feeds, work offsets/tool-tip length, and complete example playback with chunked versus single seeks. The 0.01 mm finished result uses a 0.001 mm arc sagitta bound; live 0.05 mm uses 0.005 mm. These bounds describe arc approximation, not the combined stock or controller accuracy.

The saved sampled-path streaming benchmark at 0.05 mm (221 seeks) measured 12.391 s with forced full mesh rebuilds versus 6.595 s with actual-change invalidation and tile deltas. Prepared geometry payload decreased from 1,052,711,464 to 751,744,080 bytes. This excludes IPC and GPU costs and does not establish a frame-rate improvement. Earlier benchmark tables above describe the previous cached-full-mesh implementation.

For the complete controller-to-stock path benchmark, run `cargo test -p vmill-desktop direct_path_streaming_benchmark -- --ignored --nocapture`.

## Desktop smoke check

The rebuilt application completed the starter at 100% with 44.08 s programmed time and 44.14 s active elapsed time. The pocket and centre hole were visible. Runtime diagnostics confirmed direct primitives and partial tile updates (for example 3 of 20 tiles during the 0.25 mm run). This is a functional smoke check, not an FPS benchmark or a dimensional inspection. Backend/controller/stock tests and the frontend build passed; native turning and tilted cutters were not enabled by this work.

## Result view and retained buffers

Each display reuses its own removal session. The result seeks to the complete NC duration; it is not an independent design model. Two completed grid results are retained for view switching, invalidated when the source path or stock specification changes. Grid refinement keeps the previous valid result visible with a pending indicator. Each received tile owns a compact geometry buffer so surviving tiles cannot retain whole historical transport packets. Session lifecycle and retained-buffer regression tests cover these changes.

## Independent stock and result displays

Stock and Part/Result visibility and solid/translucent appearance are independent. In the milling demo, Result is the complete NC-machined stock, not an independent target CAD model. Live, result, and offline calculations now have separate cancellable service lanes, so requesting a result cannot supersede the live job. The live grid remains capped at 0.05 mm; the result uses the selected grid. Imported CAD part display is matched through native finished-part evidence and bound asset-node identities; unpositioned source-library geometry is not treated as mounted CAD.

Exact wall-span merging reduces coplanar wall tessellation without changing dexel intervals, volume, or boundary surface area. Curved boundaries remain grid approximations; this is not adaptive contour reconstruction. Transparent overlays now write depth and use front faces to reduce self-overlap, and stock display meshes skip selection raycasts.

Mesh packet encoding now executes inside the optimized vmill-stock crate rather than in the unoptimized desktop host. An exact-byte compatibility test covers both known and unknown path tolerances. The development-build transport microbenchmark measured 256.798 ms in the old host loop versus 5.077 ms in the optimized encoder for 4,800,096 bytes. This isolates encoding and does not establish a whole-simulation or FPS speedup. Run `cargo test -p vmill-desktop transport_encoding_benchmark -- --ignored --nocapture`.

Verification for this update: 13 stock tests, 5 desktop stock-service tests and 8 frontend stock/session tests passed; the TypeScript/Vite build passed. The dev watcher rebuilt and reopened the native application. The new Stock, Result and Stock/part controls were observed during live example playback. Appearance toggles were not driven during that session because the user was actively testing.

## Growing swept-solid preview

The milling demo defaults to Swept solid (preview) in Stock / part. Rust grid remains selectable. The bundled Manifold WASM kernel runs in a dedicated worker per live/result display; no add-in or new installation is used. It subtracts convex polygonal finite flat-end cutter sweeps along fixed +Z translations. Completed arc/helix chords are unioned in batches before subtraction, while the active partial chord is recomputed from its pre-cut stock. It never uses a single convex hull across a curved path, which would remove centre islands incorrectly. Rewind reconstructs earlier stock; NC/geometry/tolerance changes terminate the old worker.

Default sweep tolerance is 0.025 mm, split between inscribed cutter polygon sagitta and path chord sagitta. This bounds those approximations, not controller accuracy or all Boolean numeric error. Smooth vertex normals preserve edges over 45 degrees. This is triangulated solid CSG, not analytical BREP, and supports verified fixed +Z flat-cutter primitives only. No turning, tilted cutters or arbitrary tool geometry is implied.

Worker requests are coalesced, at most one in flight, with a 40 ms minimum request interval. A nominal 30 ms work budget returns partial progress and continues toward the newest requested time; an individual Boolean cannot be preempted. Model display is capped at 250,000 triangles with an explicit error. The representative 85-update face/helix/pocket test measured 3.42 s total and 157 ms maximum update in an initial run; with the desktop starting concurrently it measured 4.90 s total and 234 ms maximum. Final geometry had 3,922 triangles. These are local prototype timings, not guaranteed frame rates.


### Native streaming improvements (2026-12-24)

Live grid is now the default at 0.15 mm; solid Boolean mode remains optional.
The Rust core specializes constant-depth flat-end sweeps using capsule membership
without solving Z-contact quadratics, avoids compaction when no material changes,
and uses fixed-size dirty-tile lists. Adjacent tile meshes are invalidated only
when a changed dexel touches their shared boundary. NC interpretation, controller
feed timing and geometric resolution are unchanged.

The stock-bench executable accepts an optional update count, e.g.
`stock-bench imports/material-example-samples.json 0.15 221`.
It measures cutting plus mesh-delta generation and binary encoding, excluding
IPC, GPU upload and rendering. In local development runs, boundary-aware updates
reduced 221-update elapsed time from 2.63 s to 1.96 s (about 25%); meshing/encoding
from 2.09 s to 1.46 s and transport from 106.5 MB to 96.4 MB. Both runs removed
50668.584269663734 mm3 and produced 6288 final triangles. These are prototype
measurements, not application FPS or an overall accuracy guarantee. Existing
independent per-column, rewind, helix and cached/full-mesh comparisons pass.
This is still a fixed +Z flat-cutter Z-dexel engine, not a complete CAM planner,
turning engine or arbitrary five-axis removal engine.

### Stack-based meshing and compact packets (2026-12-24)

Wall extraction now keeps zero/one/two exposed intervals on the stack; complicated
multi-interval cuts retain the general vector fallback. Independent interval,
volume, mesh and rewind checks remain unchanged. Packet version 3 omits canonical
quad indices and reconstructs the identical triangle order in the viewer. Generic
triangle meshes keep explicit indices. The viewer still accepts versions 1 and 2,
validates compact counts/flags, owns retained tile buffers and avoids allocating
an intermediate index buffer. There is no mesh decimation or coordinate quantization.

For the same 0.05 mm, 221-update saved sample benchmark: previous 6.43 s total,
4.66 s meshing/encoding, 475.6 MB, p95 130.2 ms; current 4.54 s total, 3.05 s
meshing/encoding, 317.1 MB, p95 66.8 ms. Both produced 19790 triangles and removed
50664.929999999906 mm3. Maximum update remained 152.1 ms in the current run. These
CPU/encoding measurements exclude IPC, JS decoding and GPU rendering; they do not
establish 60 FPS or application latency. Run the benchmark again on target hardware.


### Finished part and synchronized grid playback (2026-12-24)

The milling example's Part view now uses the closed swept-tool Boolean result
when direct NC primitives are available, independently of the live stock engine.
This is a triangulated solid with the configured Boolean tolerance, not an exact
analytical BREP. Live grid stock remains a separate approximation. Grid outlines
exclude unmatched tile boundaries and coplanar quad divisions; only matched sharp
creases are drawn. Boolean results retain their usual feature-edge extraction.

Grid playback prepares a bounded queue on the isolated Rust `playback` lane.
Machine pose and stock mesh are published for the same simulation timestamp.
Slow preparation waits rather than displaying stock from a later/earlier cut.
Speed changes and seeking invalidate queued frames. Large packets reduce queue
capacity. This applies to the milling example's grid playback; Boolean live mode
and arbitrary imported CAM removal are not covered. Positioning/reset sweeps
remain separate from cutting playback. Unit checks cover timestamp ordering,
queue invalidation, retained-frame immutability and cancellation. UI validation
of sustained frame rate remains required.
