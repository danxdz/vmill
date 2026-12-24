# Recovery merge verification — 2026-12-19

## Passed

- Full Rust workspace regression suite, offline. Relevant suites: 31 recovered controller tests and 32 desktop tests passed. Three existing live/native-CAD tests were skipped for their documented fixture/runtime requirements.
- Final controller-only rerun after machine-program filename resolution and end-state corrections: 31 passed.
- Desktop TypeScript: `tsc --noEmit`, passed.
- Desktop production Vite build, passed. The bundled Manifold worker and WASM asset are emitted locally. Existing large-chunk warnings and Manifold's conditional Node-module/build-time-URL warnings remain; browser worker execution was not interactively verified.
- Stock regression tests: 4 passed (feed removal, rapid exclusion, tool-change discontinuity, invalid stock).
- Bundled XYZ controller example completed in 6.32 simulated seconds, with 65 display frames and 314 cutter samples. Feeding those samples through the bundled stock implementation reduced the 96,000 mm³ box to 94,359.03171240234 mm³ over 301 cutting segments.
- Bundled dual-channel example completed: independent X endpoints 3 and 30, both WAITM participants recorded. This exercises per-channel offsets, variables and a subprogram return.

## Not validated / not complete

- Interactive Windows editor, save/reopen and browser-worker smoke test.
- Native G200 NC mapping, actual machine/tool-change/chuck actions, fixture/holder/machine collisions and production controller equivalence.
- Complete 840D/PLC/backup interpreter, G18/G19 arcs and canned cycles.
- StepMill STEP section/profile generation and unrelated legacy VMill workspace modules.

The recovered stock result is a fixed-axis polygonal simulation prototype in controller coordinates. It does not certify native machine placement, machining accuracy or cycle time. See RECOVERY.md for the precise implemented subset and next adapters.

## File dispatch correction

Fixed the main Open button sending controller setup JSON to the machine-project importer, which produced `missing field schema`. Main Open now dispatches both formats, preserving the current machine for controller-only files. Controller Open setup also accepts embedded setups in machine projects. New standalone files declare `vmill-controller/1`; existing unversioned setups remain supported. Invalid formats receive descriptive errors.

Verification: 6 shared document-loading tests and 1 backend non-mutation/error test passed; desktop TypeScript and production build passed. Interactive UI validation remains outstanding.

## Legacy browser schema collision correction

Reproduced `missing field mounts at line 791 column 1` with the exact bundled `lathe-project-v06.json`. Added an explicit browser-format adapter rather than supplying fake/default mounts.

Verification: 37 desktop tests passed, including 4 migration tests; 3 existing live/CAD-dependent tests skipped. All 29 migrated component world poses match the original browser engine at X=20, Z=10, base offset [3,4,5], turret station 4. All 29 geometry assets survive save/reopen. The 8 document-dispatch tests, desktop TypeScript check and production build passed. Interactive Windows rendering remains unverified.


## Axis-slider / machine-playback checks

- Desktop Rust: 39 passed, 3 environment-dependent native tests ignored. New tests apply a bound X/Z NC frame through the desktop adapter and verify real turret world-pose movement; unbound, wrong-kind, travel and native-mapping cases remain blocked.
- Document routing: 8 passed.
- TypeScript and production frontend build passed (existing Manifold/chunk-size warnings remain).
- Interactive Windows drag/playback has not been visually verified in this patch session.


## Live simulation cleanup verification

- Reproduced the reported no-movement state in the running VMill desktop: disconnected XYZ milling example on the industrial X/Z/C lathe.
- After the cleanup, loaded Machine sample and clicked Run. Observed moving 3D assembly with X=-98.303 and Z=-93.303 at 0.30 s, returning to X=-100 and Z=-95 at program completion.
- Scrubbed the timeline to 1.40 s: X=-90.525 and Z=-85.525 matched the jog readouts and visible assembly. Reset restored X=-100, Z=-95 and 0.00 s. Left the app on this matched sample at its starting position.
- 13 Node checks passed (5 new machine compatibility/sample checks plus 8 document-routing checks). Final TypeScript and production frontend build passed; existing vendor/chunk warnings remain.
- This verifies generic axis playback and timeline/reset behavior. Native CAM controller mapping, automatic tool mounting, spindle animation and collision verification are not implemented by this UI patch. VERICUT archive was inspected only; no VERICUT import added.


## Smooth playback and speed verification

- Rust: 33 controller tests and 39 desktop tests passed; 3 environment-dependent desktop checks ignored. New tests verify 60 mm at F600 ≈6 s, F300 ≈12 s, diameter-programmed X60 at scale 0.5 ≈3 s, reported feed and 20 ms sampling.
- Node: 10 playback/machine checks passed, including wall-clock catch-up, multipliers, timestamp interpolation, endpoints, stationary/single-frame programs and existing machine sample bindings.
- Live desktop: ran the lathe sample at 1× and 5×. At 5× observed time 1.34 s, synchronized interpolated X=8.600 and Z=-8.600, F600 and moving assembly. The sample completed and returned to its starting coordinates. Left the multiplier at 5×.
- TypeScript and production frontend build passed (existing vendor/chunk warnings remain). Continuous frame rate depends on rendering/IPC capacity; no measured 60 FPS guarantee is asserted.


## Mounted tool selection checks (2026-12-20)

- Rust: 35 controller and 42 desktop tests passed; 3 environment-dependent native/CAD tests ignored. Checks cover M6 preselection, direct T selection, combined M6/T/motion blocks, T0, real pocket indexing, active-point persistence, conflict/missing-map rollback and stale cutting-point rejection.
- The bundled two-tool project reopens and replays every frame through the desktop adapter, visiting pockets 3 and 1, then clearing the cutting point.
- Node: 19 document-routing, machine-binding and playback checks passed, including discrete tools at timeline boundaries. TypeScript and production frontend build passed; existing vendor/chunk warnings remain.
- Live desktop observation: the mounted-tool example was loaded and its completed display showed T0, 2.96 s and X/Z at zero. Intermediate visual states were not independently verified because input was detected in the window. Automated checks cover those tool states.
- Full physical ATC, native CAM controller mapping and cutting/collision alignment are not validated by these checks.


## Timed indexing follow-up

Added true indexing joint samples at 180 degrees/second, held X/Z throughout rotation (including interpolated endpoints), inactive points in transit, and activation only at the destination pocket. Demo uses T3/T1 on an eight-pocket turret with two occupied pockets. Rust regression replays the animated timeline through the desktop adapter, verifies intermediate angles, held slides, one second total added for two 90-degree moves, both destination pockets and final T0. Frontend regression separates indexing joints from continuous NC axes and interpolates the turret angle. TypeScript/production build passed. Interactive animation not independently verified in this follow-up.


## Edge visibility / Generator Studio comparison

Compared Generator Studio static/viewer3d.js, static/render3d.js and mesh3d.py. Its STEP display uses Three.js, B-Rep normals and sharp edges; VMill already uses this approach through its PartVeo backend. The VMill Edges checkbox reached CAD outlines but preset mesh surfaces had no outline geometry. Added toggled feature-edge overlays to lathe and mill presets, PartVeo line contrast and face depth offset. Existing CAD caches retain their feature edges, including intentionally empty lists; legacy frontend assets without the field can use their sampled edge polylines. Preset outline geometry refreshes after dimension changes and disposes when toggled off.

TypeScript/production build passed. Three.js geometry smoke check: a box yields 12 edges and a smooth 48-sided cylinder yields only 96 rim segments (no triangle diagonals or longitudinal facets). No running VMill window was found for interactive verification. Existing vendor/chunk build warnings remain. Native colors and B-Rep normals preserved.


## Appearance and direct-import integration checks

- TypeScript and production frontend build passed with the unified Appearance controls. No interactive Appearance test was performed.
- Desktop offline suite: 44 passed, 3 native/CAD checks ignored before adding the current-CAM checks. The new focused native setup/stock round-trip and long-identity lookup check also passed.
- Offline PowerShell package fixture passed: native setup identity, finished-part evidence, human label and result-stock binding survive package generation. Exporter PowerShell syntax passed.
- User-approved single live extraction succeeded for OP10_Pièce TEST tournage, six tools and seven operations; each operation reported one native active point with complete=true. Source dirty-state comparison passed. The source design had two shapes, so isolated finished-part export remained unresolved. No initial-stock shape or machined result-stock geometry was exposed in the setup evidence. Actual VMill STEP-import validation follows separately.

Actual current-CAM STEP import passed using the exported package (no additional TopSolid calls): five axes, 27 nodes, 20 rendered assets, six tools, seven operations and one native setup part. The cached repeat completed in 3.23 seconds. Details: imports/current-cam-import-validation.log. Controller/channel bindings, native pose/direction, tool attachments and work offsets remain unvalidated; NC playback stays blocked.

## Context menu and component colors

The full-window context-menu dismiss button inherited the generic button hover background. Its hover/active/focus states are now explicitly transparent. Selected component properties offer a saved custom color or global appearance fallback. Overrides apply to CAD and preset geometry, retain selection highlighting and survive ordinary/native CAM project reopening. Production frontend build passed; desktop suite passed (45 tests, four environment-dependent checks ignored), including color persistence and invalid project color rejection. Interactive right-click confirmation remains with the user.

## CTX400 / parametric editing checks

Read the current TopSolid machine through the existing portable Automation SDK: CTX400, six rigid groups, X/Z/Z2 linear axes, Drehen 2 spindle rotation and Pivot 1 turret rotation. No mechanism errors; machine dirty state false before and after. No geometry export or TopSolid edits in this inspection. Gateway named machine tool failed; the SDK read succeeded.

Production frontend build passed. Desktop suite: 48 passed, four environment-dependent tests ignored. New checks cover generated pocket movement with the parent axis, rejection of occupied-pocket reduction, ordinary 12-pocket turret save/reopen without duplicate frames, native 10-pocket rotated body and edited axis travel save/reopen, and invalid count rejection without mutating the existing state. Full CTX400 simplification and interactive visual comparison remain unperformed; original geometry is active until a user applies a component body. Native NC playback blockers remain.

## CTX400 independent preset validation

Production frontend build passed; desktop suite 51 passed, four environment-dependent tests ignored; five existing camera/framing checks passed. New machine tests verify the turret home center (372,0,822), independent X/Z/Z2 motion, fixed chuck, real pocket indexing and portable project reopening within numerical tolerance. Controller regression simulates and applies an X/Z out-and-back program while chuck and tailstock remain fixed. A portable example was generated with this motion setup. Saved spindle travel accepts the native ±360000-degree range. No interactive visual test, cutting, collisions, PLC or production machine-backup validation was performed.


## Simplified inspector / shaped CTX verification

Production build passed; desktop suite 52 passed with four environment-dependent tests ignored; six camera/framing checks passed. Verified default casting profiles, rejection of crossing contours, concave profile acceptance, saved dimension/shape persistence, independent motion and default open-side CTX orientation. An offline orthographic polygon preview was inspected to check the revised casing and slanted layout; this was not an interactive VMill rendering test. Updated portable example generated in place. No additional TopSolid export or document modification was performed for this reshape.


## CAD interaction / extrusion editor verification

Production frontend build and TypeScript check passed. The focused JavaScript suites passed 25/25, covering open/closed insertion, invalid contours, complete planar face removal without source mutation, picking through a hidden face, cycling/wrapping, posed section extrusion, native/component colors and hidden-parent export behavior. Desktop Rust tests passed 52 with four environment-dependent tests ignored. Existing manifold bundling/chunk warnings and the unused cad::arr warning remain. No interactive mouse/keyboard test of these new controls was performed; live NC/CL path editing is not connected.


## Sketch constraints / turret positioning validation

TypeScript and production frontend build passed. Focused JavaScript suites: 30 passed, covering driving dimensions, fixed-point conflicts, drag propagation, constraint remapping, invalid inputs and existing CAD picking/rendering contracts. Desktop Rust suite: 55 passed, four environment-dependent checks ignored. New regressions cover radial turret free angles, whole-assembly translation/rotation, individual pot offsets, repeated regeneration and project reopening, geometry-center movement carrying pots, and constrained-section persistence with backend rejection of unsatisfied dimensions. No interactive VMill test was performed for these changes; user confirmation of star/radial T jogging and Position controls remains pending. No new TopSolid extraction or machine document edits were performed.


## Simplified pot placement checks

TypeScript and production frontend build passed. Desktop Rust: 56 passed, four environment-dependent checks ignored. Machine crate: 14 unit tests and five integration tests passed. New coverage checks front-face and radial pots at the body depth center, positive/negative offsets after project reopening, zero-radius placement and rejection of negative radii or an empty body. Interactive confirmation remains pending; no TopSolid modification was performed.


## Live pocket cut verification

TypeScript and production frontend build passed. JavaScript: 35 tests passed, including real radial/front-face blind-bottom ray tests, untouched neighboring material, cut enable/disable, relocated pocket frames, rotated/translated bodies, 18-pocket finite geometry and matching documentation meshes. Desktop Rust: 57 passed, four environment-dependent checks ignored. Machine crate: 14 unit and five integration tests passed. New project regression verifies cut diameter/depth and enablement after reopen, old-layout defaults, and invalid dimensions. No interactive test of auto-submit focus/timing or first-use browser WASM initialization was performed. No TopSolid document was modified and no extra dependency was installed. Existing bundler and unused-function warnings remain.


## Connect relationships and default bore checks

Production frontend build and TypeScript passed. JavaScript: 35 passed across CAD editing, sketch constraints, viewport, actual pocket subtraction and documentation suites. Desktop Rust: 68 passed, four environment-dependent tests ignored. Machine crate: 14 unit and five integration tests passed. New coverage checks allowed relative motion for planar/concentric/point relationships, legacy rigid records, reusable axis references, position-only hierarchy preservation, explicit cross-branch reparenting, cycle rejection, turret-following motion, save/reopen and new versus saved cut defaults. A position-only validation bug found during testing was corrected: temporary reparenting now validates the graph, and full resource validation happens after restoring the original parent.

Interactive selection, drag constraints, and visual pocket verification in the running VMill window remain pending. No TopSolid document was modified. Existing unused-function and bundler warnings remain. G53/G54 coordinate-frame work is still a plan and is not included in this implementation.


## Pocket lighting normal correction

User screenshot exposed raised-looking bore walls. Final-solid normals were calculated correctly, then getMesh(0) reapplied source cutter transforms and subtraction-side flips. Export now uses getMesh() after calculateNormals. A numerical inspection found 96 incorrectly outward-facing wall samples before the correction and zero after it; 48 blind-bottom samples now point toward the opening. The shared geometry path corrects live and documentation output. Pocket and documentation tests: 18 passed, including a new cavity-wall/bottom normal regression. Frontend production build passed. Interactive confirmation remains pending; transparency when fading other components still exposes otherwise hidden interior surfaces by design.


## Mesh collision implementation checks

Production build/TypeScript passed, including a separate ES-module collision worker and vendored WASM asset. 48 focused JavaScript tests passed (12 new collision regressions plus CAD, pockets, sketch, framing and documentation suites). Collision regressions cover known overlap volumes, containment without triangle crossings, separated/touching solids, overlapping bounds without actual contact, hidden parts, CAM source exclusion, fixed versus moving groups, symmetric pair exclusions, invalid/missing meshes, clearance inside real bores, refreshed cached geometry/world transforms and non-rigid connections.

The first worker build exposed Vite's default IIFE/code-splitting incompatibility; worker output is now ES modules. No Rust source or external dependency changed for this feature. Interactive pause timing, red highlighting and worker loading inside the running Windows WebView remain unverified. Geometry tests do not establish continuous-motion coverage; sampled detection can miss fast crossings. Controller/jog pause is asynchronous and does not undo motion already applied.


## Camera preservation and horizon checks

Production build/TypeScript passed. Fourteen targeted framing/CAD tests passed, including a new face-alignment regression for X/Y/Z-up, opposite face normals, top-view singularities, perpendicular normalized view/up vectors and invalid normals. Camera fit was removed from STEP-import success handling and asset/isolate/selection dependencies; extent/light refresh remains independent. The view selector no longer resets the fit counter as a side effect. Interactive WebView verification of camera preservation during STEP replacement and body/face double-click remains pending.


## Swept Play/Reset and bounded Rust checks

Production build/TypeScript passed. Desktop Rust: 74 passed, four environment-dependent tests ignored. Playback/jog JavaScript: 11 passed. Six added Rust motion regressions cover far-target bounded increments, exact arrival and reverse reset travel, stalled-frame time caps, physical diameter scaling, invalid destination/timing atomicity, zero elapsed time, speed override and indexed rotation holding slides. Added JS coverage verifies that even long delays/high override stop at NC timeline corners. Source command/structure verification passed.

The running debug executable was observed newer than the updated Rust source, with the process started after that build; the live window should therefore contain the updated backend. User offered to test Play/Pause/Reset now; results are pending. Interactive Stop/collision interruption, perceived smoothness and feed-time behavior are not established by unit tests. Ordinary reset/seek does not perform clearance planning or continuous collision detection.


## 2026-12-20 CTX / coordinates / face features

- CTX four-corner actual mesh audit: home 0 pairs; X-inward 0; Z-inward 0; simultaneous inward 5 actual turret/chuck/jaw/stock overlaps. Two datum-only nodes remain explicitly unchecked.
- JavaScript coordinate and face-sketch checks: 5 passed (machine minus WCS offset, alias mapping, immutable zeroing, primitive face decoding/outline, planar-only native selection).
- Bundled portable OCCT: 6 functional tests passed (actual cut volume, saved STEP and second cut, added volume, rotated face, ineffective cut, empty solid, disconnected extrusion rejection).
- Rust and frontend build results are recorded in the accompanying final validation run. Interactive UI flow has not been exercised in this change.

Final run: frontend type-check/production build passed; 113 Rust tests passed, 4 ignored; 12 JavaScript checks passed; 6 portable OCCT tests passed. Existing unused arr, vendor module-externalization and bundle-size warnings remain.


## 2026-12-20 compact viewport controls

Viewport controls now group speed, selection/visibility, appearance, and camera options into accessible icon menus with tooltips. Iso/Fit and axis-panel visibility remain direct actions. Popups close on outside click/Escape and opening another menu. Existing fade, hide/restore, isolation, finishes, colors and lighting settings remain available. Speed slider shares the existing simulation/jog override.

Added real orthographic/perspective camera switching, preserving orbit target, direction, horizon and scale at the target plane; orthographic pan, cursor zoom, resize, Fit and face orientation are supported. Wireframe uses the display tessellation and applies to native and procedural body materials; CAD geometry remains unchanged. Three projection regressions pass (target-plane scale, zoomed round-trip, aspect resize). Live desktop interaction remains to be checked by the user; no user project was opened or saved. The previously reported edge artifacts have not been independently corrected by this toolbar change.
