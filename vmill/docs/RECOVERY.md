# Recovered CNC features in the maintained VMill application

Updated 2026-12-19. This modifies the existing application; there is no replacement application folder or new runtime installation.

## Available now

- Simulate → Controller NC: editable NC, channel selection, MPF/SPF/NC loading, backup text-folder inventory, Siemens JOB selection, setup export/import, playback/pause, timeline and block stepping.
- The main project Save/Open includes `controller_setup`; standalone setup files remain available. Build/Simulate switching preserves the editor.
- Native Rust controller crate recovered from `C:/works/git_clone/vmill/machine-core/src/lib.rs`. Browser/WASM bindings removed from the controller; CAD and machine world transforms remain with the existing backend.
- G0/G1; G17 G2/G3 including helical Z; G20/G21; G90/G91; G54–G59; XY G40/G41/G42; G43/G49; explicit T/D/H tool entries; S and M3/M4/M5/M8/M9 state. M6 is an event or a configured standalone macro, not a guessed machine tool-change motion.
- Bounded Siemens-style variables/expressions, DEF REAL (supported variable names), exact labels, comparison IF GOTOF/GOTOB, numeric L/BP-style subprogram lookup, M17/RET returns, probing argument presence flags and configurable standalone M-code program aliases. No Python eval or external program execution.
- Independent channel motion/offsets and normalized WAITM barriers, with invalid participants, shared physical-axis ownership and deadlocks reported explicitly.
- M0/M1 stop the preview. Continuing through them requires the visible preview option. Unknown commands, unmapped axes, missing tools/registers, impossible arcs and travel violations are errors.
- Coordinated line interpolation replaces the old independent-axis integrator, which distorted diagonal paths. Timing does not emulate controller acceleration/look-ahead.
- Recovered Manifold stock concept runs in a worker using the existing package's bundled runtime. A separate result viewer displays a box-stock, fixed +Z flat-cutter prototype in controller coordinates. It requires a single XYZ channel and actual `radius`, gauge-to-tip `length`, and `cut_length` in the tool table. Rapid moves do not cut. No compensation-register radius is substituted for actual cutter geometry.
- The original X/Z preview remains available under its legacy control. TopSolid import, native graph, assembly tools, PartVeo finishes, edges, free camera and manual kinematics remain in place.

## Try it

The main **Open** button recognizes both machine projects and controller setup files, including older setups without a schema marker. Opening a standalone controller setup keeps the current machine and switches to Simulate. **Open setup** also accepts a machine project containing `controller_setup`.

1. Restart the desktop app if its Rust backend has not automatically rebuilt.
2. Select Simulate → Open setup and choose `examples/controller-xyz.vmill-nc.json`.
3. Run preview, then Play or Step block. The example uses disconnected controller axes so it does not invent a native machine mapping.
4. Open Recovered stock removal. Its default box matches the example; compute the result stock. The result is a polygonal simulation mesh, not a new B-Rep kernel.
5. Try `examples/controller-dual-channel.vmill-nc.json` for independent channels, offsets, subprograms and WAITM.

For generic machine presets, explicit matching physical-axis targets can enable Move machine axes. Native TopSolid machine playback remains blocked until controller/channel/tool/work-offset bindings are validated. Controller preview does not clear native import blockers.

## Source recovery status

| Source | Recovered | Still pending |
| --- | --- | --- |
| Old `vmill` | Native NC engine, direct-code workflow, tool/offset state and worker stock concept | General holder/fixture/machine collisions; full stock-to-native-machine transform integration; other unrelated legacy workspace modules |
| `840d` / `840d2` | Program resolution, JOB channels, variables/subprogram/probing patterns and WAITM behavior, rewritten with bounds and exact tokens | Complete Siemens language, OEM cycles, controller backup parameter mapping, PLC/chuck/turret/resource behavior |
| `stepMill_web` | MDI/event-oriented workflow concepts in the common controller UI | Its defective interpreter and placeholder arcs were not merged |
| `stepmill` | Audited for geometry-assisted programming | STEP section/profile generation is not integrated; PythonOCC dependencies and profile orientation/chaining must be adapted to the portable CAD backend |

This is a working controller/stock recovery milestone, not completion of every feature in every older repository. G18/G19, canned cycles, probing measurement effects, arbitrary OEM macros, shared-axis ownership transfer and full production NC verification are not implemented. Unsupported behavior stays visible.

## Provenance and modifications

The recovered engine retains its original tests and has additional integration tests. Changes include native bindings, zero default tool geometry, strict front-end validation, explicit directive scheduling, coordinated motion, arc checks and travel-error reporting. The original older VMill license is retained at `crates/vmill-controller/LICENSE.recovered-vmill`. Manifold's original license is included beside its bundled files. No StepMill GPL source was copied into the runtime.

Validation commands: `cargo test --workspace --offline`; `node --test qa/recovered-stock.test.mjs`; desktop `tsc --noEmit`; desktop `npm run build`. Results are recorded in the recovery QA report. Live native NC mapping and interactive Windows stock-worker validation remain outstanding.

## Browser project compatibility

Main Open now imports the bundled `examples/lathe-project-v06.json` with format `vmill.project/0.6`. Its numeric schema 1 is distinct from desktop schema 1; the format tag takes precedence. The adapter retains all 29 component geometries and colors, parent mounts, object offsets, X diameter scaling, saddle orientation, Z motion and turret indexing. Component names remain visible; internal aliases map the older names to the desktop graph.

Boxes and cylinders stay explicitly identified as browser primitives, not STEP/B-Rep imports. No CAD runtime installation is needed for them. Legacy station type names are retained as station labels; they do not establish native holder/tool assemblies. Mesh assets and unknown geometry/module types are rejected explicitly rather than discarded. Save writes the supported desktop format, including the machine name and portable primitive definitions.

The legacy import regression checks include the exact 791-line fixture, all-component pose comparisons against the original `web/core.mjs` engine, diameter/offset motion, save/reopen, and rejection without changing the open machine.


## Axis jogging and controller playback

The Kinematics panel now has a position slider beside the jog buttons for each continuous (non-indexed) axis. Slider values are program coordinates (including diameter-programmed X), use imported travel bounds, and apply through the existing Rust joint/transform authority. Drag updates are coalesced and serialized; sliders follow snapshots during NC playback. Indexed turrets keep station selection. Manual mutation is disabled while controller playback runs.

Controller physical-axis bindings are visible above the NC source. Bind each channel axis to a compatible machine joint, then Run preview and Play. Binding a joint copies its current position and travel to the controller setup; offsets remain explicit. Valid previews enable Move machine axes automatically. Unbound axes, incompatible joint types, missing driven nodes and physical travel errors show a playback blocker before any frame is applied. Preview-only playback remains available. Play applies the current/first frame before advancing and restarts from the beginning after reaching the end.

For the recovered lathe, open `examples/lathe-project-v06.json`, then `examples/controller-lathe.vmill-nc.json`, Run preview and Play. The matching X/Z sample moves the machine without requiring the XYZ mill example to be mapped onto a lathe. Mounted tool selection and indexing are described below; magazine-to-spindle transfer is not implemented.

Imported native CAM machine joints can be jogged, but NC playback still requires verified controller, channel, tool and work-offset mapping. This patch does not remove that blocker.


## Clean simulation controls

Run computes NC and starts machine-axis playback when the preview has valid physical bindings. Unbound axes bind automatically only to an unused, same-name joint of the same kind on a non-native preset. Existing explicit targets are retained. Native CAM mappings remain blocked until validated. An XYZ example opened on an X/Z/C lathe remains incompatible because Y has no physical target.

File contains NC, backup and setup actions plus Machine sample. The sample uses the current preset's linear joints and positions, moves within their travel and returns; it does not represent a cutting or collision-verified program. Setup retains bindings, motion mode, stops, tools/offsets/macros JSON. Stock and diagnostics remain available in collapsed sections. Jog settings are collapsed; position sliders stay visible. The generic simulation layout hides the empty component inspector to give the machine more space. Build tools and the legacy X/Z preview remain available.


## Feed-timed smooth playback

Playback uses elapsed monotonic wall time rather than waiting 100 ms plus IPC/render time per frame. The compact transport speed selector provides 0.25×, 0.5×, 1×, 2×, 5×, 10× and 20×; its multiplier changes playback time without rewriting NC F values. Requests are serialized, and delayed rendering catches up to the clock rather than queuing old poses. Axis positions and readouts interpolate between timestamped samples on animation frames; the controller exports every 20 ms integration sample instead of decimating to 100 ms.

At 1×, supported linear feed-per-minute moves follow programmed F and physical travel distance. G94 is accepted explicitly. Bound lathe diameter X uses the machine's physical-per-program scale when computing coordinated feed distance. G95 remains unsupported and rejected. The readout shows modal F (or G0 for rapid). G0 still uses the controller preview's rapid model; acceleration, jerk, inverse-time/per-revolution feed and calibrated mixed rotary/linear TCP timing are not production cycle-time models.


## Mounted tool changes (2026-12-20)

In Simulate > Setup > Tools, map each NC T number to an existing mounted cutting point. Pocket numbers and T numbers are independent. Select activation by T for direct turret selection or by M6 for preselection followed by load. Turret activation includes timed indexing with slides held and all cutting points disabled during rotation. The current indexing preview uses 180 degrees/second and stays within configured rotary travel; it is not calibrated PLC or ATC timing. Fixed spindle activation remains instantaneous. T0 clears the active cutting point when loaded under the chosen mode.

Run, stepping, reset and timeline scrubbing apply the tool state at that timestamp. Mounted turret selection indexes its actual carrier and activates only the mapped point. Missing mounts, shared-carrier conflicts and changed geometry invalidate playback before applying an incorrect pose. Removing a point also removes its saved active selection. Setup mappings and active points survive project save/reopen.

Open `examples/tool-changes-lathe.vmill.json` for a portable two-tool demonstration: T3 selects pocket 3, T1 selects pocket 1, and T0 clears the point. Geometry in this example is illustrative preset geometry. Existing fixed spindle mounts can activate a point; magazine-to-spindle assembly transfer is not implemented. Native CAM playback still requires verified controller, channel, tool and work-offset mapping.


## Visible turret indexing

Turret rotation is part of the controller timeline, so Play, speed override and scrubbing use the same physical joint angle. The destination point becomes active after rotation. The demo has eight pockets with two occupied (1 and 3); NC tool IDs can still map to different pocket numbers, such as T25 to pocket 3. Reopen the bundled example to load the simplified T3/T1 program.


## Appearance and shared TopSolid transfer

Appearance is the single viewport popup for render material, native/custom part color, studio/custom background, exposure, key/fill lights and edge visibility/color/strength. These persisted viewport overrides do not change source STEP colors. Physical inversion is in the existing Axis Configuration editor.

Open TopSolid CAM uses the portable Tools Manager specified by the relative tools_manager path in topsolid-import.json. VMILL_TOOLS_MANAGER overrides it and accepts either the outer bundle or inner application folder. Ambiguous automatic discovery now requests configuration rather than selecting an arbitrary installation. Process output is saved to imports/TopSolid-import.log on subsequent button imports.

Transfers preserve native setup, finished-part evidence, initial-stock evidence, result-stock bindings, appearance and tool metadata. Native asset IDs map explicitly to VMill nodes, so geometry inspection works independently of truncated display labels. Unverified mounting stays in the source library; imported data does not enable unvalidated NC playback. Tools Manager does not run verification to manufacture result-stock geometry during this read-only import.

## Parametric machine components

Select a component, unlock it through its existing context menu, then open the Geometry tab. Body source selects original geometry or an editable box/cylinder/turret. Box size, cylinder diameter/length, local center and rotation, turret dimensions, pocket count (2–32), pitch radius, phase, mounting direction and axial offset are stored with that component. Source CAD is retained for restoration. Initial box bounds come from the CAD tessellation, so they are editing defaults rather than verified design dimensions. Pocket count is user-specified, not inferred from loaded tool numbers. Native generated pockets are real child mounting frames following the existing motion graph. The original single-turret preset reuses its existing stations rather than creating duplicate pockets. Reducing occupied pockets fails. These simplified bodies do not establish collision accuracy or native controller/tool-change mapping.

Axis configurations now survive native CAM project reopening. Native rotary axes permit direction tuning; legacy T keeps its sign-based indexing constraint. No extra configuration panel or TopSolid add-in was introduced.

## Independent CTX400-style preset

Choose CTX400 · Parametric (X/Z/Z2/C) from the existing machine selector, or open examples/ctx400-parametric.vmill.json. The portable example includes an X/Z motion-only controller setup. Existing projects are not automatically replaced.

The new profile has editable bed, headstock, spindle, chuck, three jaws, cylindrical stock, Z saddle, X cross-slide, turret support/body and Z2 tailstock/quill. X/Z/Z2 home and travel use the native CTX400 readings; C aliases Drehen 2, T aliases Pivot 1, with the turret orientation transformed so local +Z faces the spindle. Body envelopes and 12 pockets are simplified editable defaults, not certified OEM dimensions or a measured native pocket count. X uses the extracted physical scale of 1; production diameter programming must be configured deliberately. Colors and body settings are stored per component.


## Direct component controls and shaped CTX

Component color is a direct swatch with a reset arrow: component override, otherwise source face colors or the global material/default. Native face colors take priority over a material preset tint; explicit global uniform color remains available. Component settings are always visible as Position / Geometry / Axis / Mates / Align / Tool tip buttons where applicable. Shape and original-geometry selection are combined. Selecting an existing parametric component opens its Geometry tab.

The CTX example now uses simplified native casing/X-slide/tailstock section outlines from the already exported source geometry, with editable extrusion profiles, a slanted bed and separate rear/end casing. The assembly uses a 45-degree bed frame; its default camera faces the open work area. Original source dimensions inform the casting envelopes, while connecting bed/casing shapes, chuck, stock and 12-pocket count remain editable approximations. Reopen examples/ctx400-parametric.vmill.json to load the revised model. Previously saved custom machines retain their saved parameters.


## Section editor and CAD viewport controls

Geometry > Extruded section now uses a shared XY polyline editor: drag a point, double-click an edge to insert, select a point for exact coordinates, remove with Delete, undo/redo with Ctrl+Z / Ctrl+Shift+Z. Apply body commits the edited extrusion through existing Rust validation. The editor accepts closed outlines and open polylines, but actual NC/CL trajectory editing is not connected. Existing B-Rep sources remain available through Original geometry.

The viewport selection selector supports Body / Face / Edge / Vertex. LMB selects; stationary RMB clicks cycle through bodies/faces under the cursor; RMB drag pans. Double-click aligns the camera normal to the hit surface (faceted surfaces use the clicked triangle normal). Fade others is enabled by default and remembered locally. H or the hide icon hides the selected body/face; Shift+H or restore returns geometry hidden through these controls. Rendering-only face masks do not alter source topology. Restore preserves intentionally hidden native CAM source/library bodies. Native reference and attach workflows remain available; generated surface references are display selections, not native topology IDs.


## Driving section dimensions and editable turret pots

The section editor supports horizontal/vertical edges, locked points and driving edge lengths in millimetres. Select a point/edge, then use the existing editor toolbar. Driving dimensions reshape the outline; conflicts are rejected without applying the invalid result. Constraints persist with the body and are validated again by Rust. This is a straight-edge constraint editor, not a complete constrained CAD sketch system: arcs, angular constraints and NC/CL editing are not implemented.

T now offers the same slider, incremental jog and home controls as other axes alongside its station selector. Intermediate angles show Between stations and survive body regeneration and project reopening. Select the turret's Position tab to translate/rotate its complete assembly. Select an individual pot's Position tab to adjust its local mount; saved offsets follow the turret and are reapplied relative to the generated pattern rather than accumulated. Existing lock and fixed-mate restrictions apply. Turret body center/rotation edits also carry generated pots. Pattern/count changes commit geometry and settings together only after validation.


## Simplified pot placement

Parametric turrets use a single shared set of geometry and pot-pattern controls; the duplicate turret setup block is omitted on that component. Front-face and star/radial modes expose their actual active radius and axial placement. Offset from center is measured through the turret depth; Center pots sets that offset to zero. Signed offsets and zero mounting radius are supported. Changing mounting direction preserves each mode's stored values. Existing per-pot pose overrides remain independent. Individual orientations and envelope settings remain under Individual pots / clearance; local shape pose remains under Shape placement.


## Live geometry and pocket cutouts

Geometry dimensions, turret patterns and component Position/Rotation fields now update automatically after a 350 ms pause on valid values. This replaces their earlier Apply controls. Invalid drafts stay in the editor and are not submitted. Axis configuration, assembly/mate and cutting-reference commands retain their existing explicit workflows. Existing layout parameters are preserved; the turret editor labels the mounting locations as pockets, and no longer duplicates the pattern in another visible panel.

Cut pockets is opt-in. The editable default hole is diameter 30 mm, depth 70 mm. The existing bundled Manifold engine subtracts cylindrical blind bores from the configured simplified turret or built-in turret body. It initializes on the first enabled cut. Bores enter the intersected outer body surface along each pocket's local negative Z, following actual pocket mount translations/rotations. Pocket caps are hidden while cuts are enabled; labels and tool-holder children remain. Native imported STEP assets are not modified by this option. This is Boolean mesh geometry, not an analytic B-Rep modification or a collision-model update. The portable documentation exporter uses the same cut geometry and omits the generated pocket-frame placeholders that would otherwise fill it. Settings persist in the existing layout schema; older projects load with cuts off and diameter/depth defaults intact.


## Unified Connect and default cut pockets

Mates and Align now share a Connect tab: pick a source and target reference, choose Position only or a persistent Mate, and choose rigid, concentric, planar or point behavior. Saved point/axis/plane references, native CAD references, local origins and configured axes are supported. Persistent relationships explicitly make the target the parent; cycles and invalid machine-resource relationships are rejected. Position only keeps the existing parent and preserves orientation for point-only placement. Machine joint nodes and generated pockets retain their own kinematics.

Concentric mates allow axial translation and rotation; planar mates allow in-plane translation and normal rotation; point mates allow rotation; rigid mates prohibit relative motion. Editing a permitted mount projects it into these allowed freedoms. This is a hierarchical single-parent connection evaluator, not a simultaneous multi-constraint CAD solver. Saved connector frames are local snapshots: changing source geometry does not associatively recompute them.

New simplified/built-in turret layouts enable actual mesh cutouts by default at diameter 30 mm and depth 70 mm. Explicit saved cut-off states and legacy files missing the flag remain off. Imported native CAD geometry is unchanged by these simplified-turret cuts. Existing live-edit behavior and all other turret parameters remain available. No dependencies or add-ins were added.


## Mesh interference monitor

The existing machine/simulation column now includes a compact Collisions section. Check pose runs a manual check; Monitor + pause checks received machine snapshots and requests a pause of controller playback, legacy playback and jog on overlap or fatal checking errors. Colliding component nodes use a red material override without modifying their stored colors. Last checked pose is distinguished from the current pose. The monitor is off by default and has no physical-controller connection.

Broad-phase world bounds only select candidate pairs. Actual positive-volume mesh intersection (>0.01 mm³) uses the already vendored Manifold engine in an ES-module worker. Closed native CAD meshes and configured parametric bodies are checked; generated pocket bores retain their voids. Unconfigured display placeholders and invalid/open solids are explicitly listed as unchecked. Visibility and isolate do not disable physical checks. Unmounted CAM source library geometry and marker-only pockets are excluded. Solids are cached in local space and transformed for each check; incoming poses are coalesced to the latest pending snapshot to avoid an unbounded queue.

Default pair filtering excludes parts with the same kinematic ancestor chain, including their expected mounted overlaps. Include fixed assemblies enables those checks. Non-rigid connections are separate motion groups. Ignore pair excludes an intentional contact; exclusions are session-only and reset through the normal project-open/new-machine actions. Restore ignored pairs makes these contacts eligible again. Intended cutter/stock contact is not inferred automatically, and the monitor does not consume evolving removed-stock geometry or distinguish shank from cutting regions within one mesh.

This is sampled interference detection on tessellated closed solids, not continuous swept collision checking, exact B-Rep clearance, a complete NC verification pass or a machine-safety guarantee. The machine may advance while a worker check is running; short contacts between received poses can be missed. Monitoring does not roll back a colliding pose. Imported assemblies that are not valid closed solids remain unchecked rather than falling back to bounding-box collision claims.


## Explicit camera framing and level face views

STEP replacement/import preserves camera position, orbit target, zoom and orientation. Imported assets and geometry/visibility edits refresh lighting and scene extents without fitting the camera. The fit effect no longer depends on assets, isolate or the selected component. Profile/name changes no longer independently trigger preset reorientation; explicit up-axis changes and view choices still apply their requested presets. Initial viewport framing and explicit Fit remain available.

Double-click a body in Body mode to frame that component while retaining the current viewing direction. Double-click empty space to frame the visible scene. In Face mode, double-click faces the clicked surface square-on and derives the horizon from the machine's selected Up axis (Auto keeps the existing profile convention). This removes prior arbitrary camera roll; looking along the Up axis uses a deterministic top-view fallback. The camera changes; native component placements, machine axes and STEP transforms are untouched. Isolate itself now preserves the camera until an explicit framing action.


## Swept controller positioning

Public controller_apply now returns {machine,reached} and performs one bounded Rust motion step rather than installing the requested pose. Start positions to the initial frame through intermediate snapshots; simulation Reset, step-block and timeline seeks use the same cancellable positioning loop. The existing Start control reads Stop while positioning. External collision pauses, hidden workbench and unmount cancel pending positioning. A request already in flight may finish its bounded step; cancellation does not roll back that step.

Rust validates the full destination, machine identity, tool mapping and travel limits before each atomic update. Positioning uses preview limits of 50 physical mm/s for linear joints and 180 degrees/s for rotary joints; ordinary playback has a 250 physical mm/s linear ceiling. Diameter-programmed coordinates retain their physical scale. Override applies to positioning and playback; per-request elapsed time is capped at 50 ms. Indexed turret repositioning holds the slides until rotation reaches its target. Cutting points are inactive during incomplete repositioning. These are simulator limits, not verified OEM acceleration/velocity data or a machine homing sequence.

Playback advances incrementally through timeline boundaries, so a delayed display/IPC tick does not skip NC corners to catch up with wall time. It slows under load instead. Reset/seek is a joint-space positioning move to the requested pose, not reverse execution of the NC program or a clearance-planned return. Legacy NC validation no longer moves axes to home. Legacy positioning uses the same Rust stepper and preserves its loaded program through intermediate snapshots. The advanced destructive Reset entire machine action still restores a preset/configuration; it is separate from controller simulation Reset.

Motion updates avoid cloning imported CAD assets or CAM packages per tick. Collision monitoring receives intermediate snapshots but remains asynchronous sampled checking, with the previously documented limits. Raw isolated frame helpers remain internal for preview validation and regression replay.


## CTX example clearance and MACH/WORK coordinates

The CTX preset and bundled ctx400-parametric example now use smaller saddle, cross-slide, tailstock and quill envelopes, with the workpiece seated in the chuck jaws. Native X 152..372, Z 122..757 and Z2 0..855 travel/home records are retained. Mesh-interference audits at four X/Z endpoint combinations report zero pairs at home and at either single-axis inward endpoint; the simultaneous tight inward corner still reports five real chuck/jaw/stock versus turret collisions. These simplified envelopes are not an OEM-certified machine model. Existing saved machines are not migrated to the revised preset.

The existing Kinematics panel shows MACH and the selected G54..G59 WORK coordinate for axes bound to the first controller channel. WORK = MACH minus that channel's offset. The Work offset section edits the actual controller setup table; Zero here sets that offset to the current machine coordinate without moving joints. Offsets persist with the controller_setup in saved projects. Controller frames publish their actual modal WCS so playback changes the readout label along with G54/G55 commands. MCS datum, joint home, travel limits, component placements and camera orientation remain separate concepts.

This release uses existing machine-axis datums; it does not add an editable MCS-to-world datum, reference-picking for work zero, origin triads, rotated WCS/TCP frames or G53/SUPA interpretation. Readouts currently follow the first channel, not a simultaneous multi-channel display. Unsupported NC codes remain rejected.

## Face sketch and native extrusion/cut

Build toolbar: select an ordinary configured or imported component, choose Sketch on face, then a planar face. The existing polygon editor provides editable lines, horizontal/vertical/fixed/length constraints and undo/redo. Copy face outline copies the outer tessellated planar boundary; holes and analytic arcs are not copied as exact curve entities. Cut or Extrude uses a signed depth with Reverse direction. The existing portable OCP/OCCT runtime performs real B-Rep booleans and returns STEP through the existing native display provider; no CadQuery/add-in installation is required.

Crossing/degenerate outlines, nonorthogonal planes, unsatisfied driving dimensions, empty results, ineffective cuts and disconnected extrusions are rejected. Locked or concurrently changed source geometry is not replaced. Node placement, joint configuration and node color remain unchanged. The committed result is persisted STEP, not an editable feature-history tree; source face references and per-face native color assignments can change after a boolean. Generated turrets retain their dedicated Turret setup workflow and cannot be converted by this sketch command, preserving pocket relationships. Interactive selection/editing still needs user validation in the running window.
