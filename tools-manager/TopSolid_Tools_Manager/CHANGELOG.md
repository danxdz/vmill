# v9.19.100 TEST - unified Studio viewer

Removes Technique selection and painter fallback. Renderer loads before views. Dossier and Gamme entry points share one interface. All ten montage operation points verified read-only. See V100_VALIDATION.txt.

# v9.19.99 TEST - native control points per operation

Read exact native point identities from stored toolpaths, retain all used points, show full labels and operation usage in tool/operation details. Preserve typed metadata and STEP-only portable baseline. See V99_VALIDATION.txt for live verification and limits.

# v9.19.98 TEST - typed publication reads

Reads the native publication type before dispatching its getter. Removes wrong-type trial calls that flooded TopSolid.log during exploration and export. Keeps native metadata, STEP-only documentation and portable operation. See V98_VALIDATION.txt.

# v9.19.97 TEST - consolidated v95 + v96

Preserves the complete v95 STEP-only documentation and viewer. Adds v96 native PDM, supplier and complementary references, nested component evidence, native CAM parameter identities, Excel normalization and read-only diagnostics. No add-in or model dependency.

See V97_VALIDATION.txt for checks and remaining live validation.

v9.19.95 TEST — STEP-only documentation and preparation
- Removed legacy GLB/STL documentation readers, links and mesh generator. Older non-STEP dossiers must be re-exported. Unrelated tool-import functionality retained.
- Default main preparation includes a candidate positioned B500 turret body and 17/17 tool occurrences using existing native occurrence evidence. The turret-specific identification is restricted to the known B500 machine/frame evidence. Other machines fall back to their available CAM environment. Positions are documentary candidates, not verified machine coordinates. Magazine excluded from scene; inventory preserved.
- Station focus defaults to first visual candidate, holder and second cutter ghosted. P1/P2 attribution remains unverified; choose focus manually. Edges on, shadows off for new views, improved aspect-aware framing and orientation menu. Saved custom pages remain unchanged; reset a page to use new defaults.
- STEP colors and component metadata from v94 retained. Prepared B500 opens with 18 cache hits, 0 conversions, 17 tools and 10 operations. 11 JavaScript suites pass; offline Chromium browser check passes, no page errors. WebGL unavailable (technical fallback); Windows native API, PowerShell source/tests, full publication/Excel/PDF and fresh dossier import not validated in this run.
- Actual machined stock, exact CAD annotation and portable Windows CadQuery remain pending. No changes to original CAD documents or source STEP data. Keep v94 rollback.

v9.19.94 TEST — STEP colors and tool components

- STEP only. Original source geometry and operations unchanged in B500 preview.
- 14 unique tool STEP sources, all matched to individual mesh solids using one-to-one envelopes in original assembly coordinates; 54,150 triangles receive missing uniform solid colors from XCAF. Existing explicit face colors retained. Mixed/ambiguous mapping is not guessed.
- Cutter and holder names, manufacturer and manufacturer/PDM references preserved when available, including inventory rows. No invented references.
- New tool views default to edges on (automatic suppresses ghost outlines), shadows off, identified holder/adapter ghosted. Unassigned P1/P2 never guessed; use manual Focus composant for station. Old custom views preserved. More options in the per-view menu.
- B500: 17 tool occurrences, 18 geometry cache hits, zero conversions. 12 JS suites passed before final metadata label correction; actual offline browser test passed after correction (metadata, color ranges, tool defaults, menu, source points, preservation of saved view data). WebGL unavailable; actual GPU appearance and full Excel/PDF export not validated.
- T8 original STEP contains 3 solids. Cutter body 52 x 12 x 12 mm, cutting portion 15 x 12 x 12 mm, planar/conical surfaces, no helical flutes. Detailed source representation not confirmed.
- Prepared B500 HTML needs no runtime. Fresh-export XCAF recovery is optional: Node.js and a compatible CadQuery/OCP runtime at CadBackend/runtime/python.exe are required; Windows runtime not bundled or validated. Browser-only exports retain existing STEP appearance behavior. Native TopSolid and PowerShell validation pending.
- PartVeo sketch-maker implementation not located in inspected branches; compact contextual menu implemented locally. Advanced exact CAD annotations still pending. No changes to PartVeo repository.

v9.19.93 — TOOL SHEET DEFAULTS TEST
- Shared family-specific defaults for Gamme Config and HTML/PDF publication: mounted station + tool + cutting point detail, or two half-width views; rotary tools with points also get a side view and native stickout caption when present.
- Default technical edges on new tool sheets. Explicit Afficher includes ghost outlines; automatic excludes ghost components; Masquer hides edges. Studio GPU verification pending.
- Detail camera chooses a source-bounds-based exterior-facing direction and a more conservative zoom. Not a guaranteed unobstructed view.
- All native tools are selected for publication by default; prepared Excel page images include all tool and phase templates, including unvisited pages. Legacy Excel source mappings unchanged.
- Saved custom pages are not overwritten. Modèle par défaut resets only the current tool/holder page after confirmation.
- No changes to native mounting or colors. P1/P2 focus is not inferred. Missing stickout is not invented.
Validation: 12 JavaScript suites passed, JavaScript syntax checked, actual B500 DOM/browser test 17 tools, 17 selected for publication, 18 cache hits, zero conversions, no OCCT worker or page errors. File navigation blocked in test environment; HTML tested via set_content. Technical fallback used (no WebGL). Live TopSolid, full Excel/PDF export and GPU edges remain pending. Exact CAD annotation/portable CadQuery and nested STEP colors remain unresolved.

v9.19.92 — PREPARATION / PUBLICATION TEST
- Gamme Config opens on a preparation overview grouped by native phase/program; for a single program with unambiguous source candidates, setup + incoming stock + design target. For multiple phases no automatic source association is asserted. Actual post-machining stock is not exported and is never substituted by the design target.
- Tool inventory defaults to all occurrences, including unused tools, in native logical order. Overview includes usage and known native pocket/support; unknown pocket identities retained. Existing GetTools(document,false) exporter retained. Complete turret 3D assembly and exact P1/P2 assignments are NOT certified.
- v91 clean static HTML and browser PDF print publication integrated into the generic template. Prepared B500 has 203 precomputed CAD views / 34 records; native stickout shown, 18 cached geometries. Fresh dossiers require optional CadQuery preparation; optional JSON loading is offered only when no CAD view is available.
- No native export API or STEP appearance changes beyond version metadata. Nested milling colors, advanced analytical annotations, actual machined stock extraction, portable Windows CadQuery runtime and complete Excel validation remain pending.
- Validation: 11 existing JS suites passed. B500 browser startup and inventory passed (17 tools, 8 used, 9 unused, 10 operations, 18 cache hits, zero conversions). Publication structure checked using stub image rendering (not a full export test); original data preserved. GPU and Windows/TopSolid live validation pending.

## Optional CAD preview (v9.19.90 baseline)

- Added optional read-only CadQuery/OCP section and projection processor.
- Added hash-bound prepared CAD views to Gamme Config and prepared-page image rendering.
- See CadBackend/VALIDATION.txt; Windows runtime not bundled.

# v9.19.90 TEST — compact CAD-style view controls
- Compact icon panels for layout, appearance, visibility, section and measurements. CAD XYZ rotation with configurable angle step.
- Matte default and four material finishes, with per-view roughness, metalness and exposure. Native colors retained.
- Mesh component picking, isolation, fade and navigation to known tool cards; ambiguous station P assignments remain manual.
- Approximate two-point mesh dimensions, persisted in page data, editable offset and rendered in view PNG. Not exact B-Rep dimensions.
- v89 cache, groups and original machining data retained. No portable CadQuery backend or perspective mode in this release.
- Validation: 11 JS suites, JS syntax, real B500 browser fallback, preset/rotation/annotation and exported PNG. GPU visual, full Excel, new save/reopen and live TopSolid remain pending.

# v9.19.89 TEST — cached geometry, groups, viewer controls
- STEP cache keyed by SHA-256, conversion revision and split mode. Optional Node.js preconversion during export when already installed; otherwise first open converts, browser cache and saved HTML retain the result. Shared disk cache in export destination (.tsm-step-cache).
- Documentary groups from components sharing one original STEP assembly frame; manual naming and role confirmation. No guessed transforms.
- Cursor-centred zoom, free screen-axis rotation, roll, double-click fit, back/left/bottom presets. Fits visibility-filtered geometry.
- Fantôme opacity 25% automatically suppresses outlines; visible and attenuated ranges retain optional edges. Corrected opacity propagation in technical fallback.
- Per-view visual X/Y/Z sections and reversed sides; open mesh cut only, no exact CAD section/caps/hatching. Native STEP unchanged.
- Native appearance diagnostics retained from v88; actual TS color mapping, GPU visual rendering, Windows export and full Excel output pending.
- Validation: 9 existing JS suites and new cache/view test, B500 cache 18 hits/0 conversions/0 failures, 17 tools/10 ops, 3 blocks/5 station associations, group editing, fade, fit, visual section and prepared HTML serialization passed. Node disk cache fixture converted once and reused on second run.

## 9.19.88 — TEST
- Gamme Config: independent page views, source selection, full/half width, height, per-component visibility/fade, per-view edges and shadows, independent cameras.
- Supplemental Excel Pages préparées sheet; existing templates retained.
- Native read-only shape and face RGB evidence, bounded sampling, no inferred face mapping. Existing STEP colors retained.
- Classification hints only; P1/P2 still unassigned.
- Actual B500 UI add/duplicate/remove/fade/camera verified; save download timed out; GPU, live TS and full Excel pending.

## 9.19.87 TEST — Visible machine holder library and studio options

- Show separately recovered machine blocks in Outils even when station matching is unresolved.
- Put candidate complete station above source-tool details. No inferred P1/P2 or machining-data changes.
- Persist global Studio edge and shadow toggles in prepared HTML. Edges are mesh-derived sharp edges (30°), not exact CAD HLR.
- Original STEP/export and Excel mapping unchanged.

## 9.19.86 TEST — STEP holder station previews

- Fix OCCT rejection of oversized embedded TopSolid Vericut XML descriptive property. Rendering copy only; original STEP and its metadata remain unchanged.
- Recover the explicit station names and holder labels from the existing Vericut export metadata; restore numeric STEP product labels only when matched to that metadata.
- Build candidate station previews from uniquely compatible named STEP components and native source occurrence transforms; T1/T2 can each contain two tools without inventing a P1/P2 assignment. Uses a 5 mm origin-envelope proximity and positive transformed mesh envelope overlap test; not a verified attachment or collision result.
- Show station preview directly in Dossier tool thumbnails and in Gamme Config tool cards. Original tool geometry, point coordinates, correctors, inventory rows and Excel data remain independent. No automatic candidate placement in Excel.
- Distinguish missing CAD Design assembly service from busy export; retain original read-only native mount path and record actual connection error.
- Tested on supplied B500 64139 dossier: 17 environment meshes imported, 3 stations / 5 tool cards, 17 tools and 10 operations; Gamme Config browser candidate rendering passed in technical fallback. Dossier station hydration passed; full page timed out in the test browser. Windows TopSolid, WebGL and Excel are pending.

## 9.19.85 TEST — Native tool creation mounting
- Read-only ownership and native CAD occurrence discovery inside exact tool creation. Export distinct holder STEP only with unique sibling evidence and both native transforms.
- Candidate combined preview in tool-local coordinates, original tool and cutting-point data untouched. Unresolved status visible above tool viewers; no manual selector in the main tool workflow.
- Original source tool images still used for Excel; an available native mount candidate is added only as an explicitly labeled supplementary view.
- Live TopSolid validation required.

## 9.19.84 TEST — Préparation ciblée
- Groupes STEP isolés par arborescence, rôles à confirmer ; brut distinct.
- Métadonnées natives CAM ToolHolder issues des lignes existantes. Association manuelle par instance outil avec aperçu indépendant et export documentaire. Aucun montage calculé ou certifié.
- Rendu v83 inchangé, STEP seul, anciennes données conservées.
- Tests Windows / TopSolid et Excel à vérifier.

## 9.19.83 TEST — STEP-only workshop documentation

TopSolid Tools Manager v9.19.83 — STEP-ONLY WORKSHOP EXPORT (TEST)

Extract into a new folder; retain v82 as rollback. Start Run-TopSolid-Tools-Manager.cmd.
Select your CAM and create a fresh workshop dossier. Confirm STEP-only export.
The existing TopSolid exporter writes .stp/.step; no new GLB or STL is generated by workshop documentation.
Open Gamme-Config.html: embedded STEP files are converted automatically in the bundled OCCT worker; Studio PartVeo is selected automatically if WebGL is available. Both HTML pages retain the technical renderer on WebGL failure. Dossier's assembled scene remains the original technical viewer; individual tool cards and source previews use Studio. Existing reports, native cutting points, tool identities, Excel template and Tool Sync are retained. Old GLB/STL dossier loaders remain for backward compatibility only.
Native STEP colors are used; independent TopSolid API effective occurrence/face appearance extraction is NOT implemented. Missing colors are neutral. Export defaults (STEP schema, color fidelity), coordinate alignment and full B500 performance need Windows/TopSolid verification. A 100 MiB encoded source budget is retained; oversized sources are kept as STEP files for manual import in Gamme Config. Original STEP is embedded and reconverted on opening. No Python/Node/admin installation needed to open HTML.

Validation: Node regression suites, actual colored STEP OCCT import, offline browser hydration in both HTML templates, duplicate tool identities, 344 triangles and two colors per fixture, no HTTP requests. WebGL context unavailable here; local file navigation blocked by environment policy, tested using offline browser set_content instead. PowerShell/TopSolid and Excel output not executed. No machining/mounting validation claimed. No real B500 STEP geometry supplied.

## 9.19.82 — Offline rendering bundle (TEST)

- Embed supplied Three.js r160, RoomEnvironment and OCCT JS/WASM in generated Gamme Config.
- Lazy OCCT worker; no manual dependency selection. Correct linear RGB to sRGB conversion.
- Keep original render and machining data. Real STEP fixture and seven JS suites pass; Windows, full WebGL and Excel pending.

## 9.19.81 — PartVeo integration preview

- Gamme Config optional local Three.js/RoomEnvironment adapter and lazy OCCT import.
- Technique remains default; original native payload and Dossier viewer unchanged.
- Vendor files not bundled; real GPU/WASM and Excel verification pending. See WORKSHOP_81_VALIDATION.txt.

v9.19.78 TEST — Fiches outils 3D configurables
- Two independent camera views per tool: orientation, roll, zoom, normalized pan and point selection.
- Save the prepared HTML to retain the views across sessions; Excel exports the same views as separate images with editable metadata and corrector cells.
- No CAD, CAM, NC, GLB or tool-mounting changes.

v9.19.77 TEST — Fiches outils interactives et imprimables
- Fiche par instance, zoom natif, points et opérations, export Excel Fiches outils.
- Données manquantes explicites; aucune modification CAM/NC.

## 9.19.76 TEST — Operation point / CNC corrector documentation

- Added per-operation documentary associations with independent native point IDs, explicit T/D pairs, evidence text and multiple records. No default T-to-D rule.
- Added operation point preview and coincident marker grouping, corrector preparation table and JSON evidence export.
- Direct Excel export appends two worksheets preserving the existing workbook and image workflow.
- Fresh CAM extraction retains native offset-related parameter candidates; no undocumented API or automatic mapping asserted.
- Verified against 59 B500 operations, actual T3 geometry and workbook bundle (artificial test assignments only); existing regression scripts and Chromium fixture passed. Windows/live CAM pending.

## v9.19.75 TEST — Native Basic compensation geometry
- Actual B500 diagnostic: 28/28 PointCompensation getters returned SmartPoint3D Basic with no ElementId; 28/28 descriptions read. 14 referenced cutting origins; 6 Basic origins remain unresolved. T6/T8 have no mounting candidates.
- Direct Basic point XYZ is read from the native Geometry field, checked for missing/non-finite values, and converted from SI metres to mm. No invented ElementId, inherited-frame inference, or CNC coordinates.
- Orange preview markers with question marks and explicit unverified alignment; referenced points retain blue. Separate native offset identities and labels retained. Diagnostic counters separate Basic previews from referenced points.
- Five Node regression scripts and Chromium synthetic fixture passed, including independent Basic previews, foreign/inherited/non-finite rejection, color recovery, and existing mounting/point transforms. Windows PowerShell fixture tests added but not executable here; live TopSolid and B500 alignment pending.
- Fresh export required: old files log the native type but do not contain Basic XYZ. Use the freshly generated Workshop-diagnostics.json and Workshop-cutting.json from the same dossier. Do not join unrelated exports by asset ordinal.
- No changes to GLB color loader, mounting engine, Tool Sync or Excel template. No collision readiness claimed.

## v9.19.74 TEST — Native cutting-point visualization
- Points de coupe toggle, source XYZ in mm, all/individual visible-point selection, origin versus compensation markers, selected points in PNG/Excel captures and saved views.
- Native candidate overlays use exactly the same transform as the geometry, followed by existing display offsets/rotations. No mounting or material renderer changes.
- Unresolved and foreign-source points are not rendered. Cutting-edge origin is a published reference, not a certified CNC compensation point. No automatic left/right or operation-to-offset inference.
- Existing native read-only compensation extraction retained, with additional publication/point/description counters for the next export.
- PASS five Node regression scripts; actual B500 data inventory (21 tools, 18 turret candidates, 14 origins, 28 unresolved compensation publications); original B500 payload unchanged; Chromium fixture marker transforms, coordinate selection, Excel capture and color recovery.
- Full B500 Chromium runtime not verified in this version: set_content timed out; file navigation blocked by policy. Windows/TopSolid live extraction pending. T6/T8 unresolved; actual operation-to-offset identity absent.
- First open the provided B500 viewer, enable Points de coupe and inspect a source tool, then generate a fresh dossier with this application and return Workshop-cutting.json (or diagnostic JSON).

## v9.19.73 TEST — Native color recovery
- Restores original tool materials on demand, retains machine grayscale and existing placements.
- Fixes reset appearance redraw and native alpha preservation on opacity adjustment.
- Displays viewer version separately from source export version.
- GLB loader and mounting unchanged.

## v9.19.72 TEST — Workshop diagnostics
- Adds per-tool mounting and cutting publication diagnostics, plus a downloadable Workshop-diagnostics.json. No new automatic placement rules.
- Next live export records bounded occurrence-scan counts and rejected transforms; prior exports cannot recover omitted native evidence.
- Compensation point labels retain the independent offset occurrence name; numeric reads no longer overwrite geometry or description status.
- Upgrade an existing standalone dossier without re-export: node Upgrade-Workshop-Dossier.js "C:\path\Dossier.html" (creates a sibling HTML; never overwrites; preserves complete source payload and export version).
- Tested: five Node regression scripts, JavaScript syntax, synthetic Chromium UI/JSON export, and non-destructive dossier upgrade. Browser test: Python + Playwright, CHROMIUM_PATH optional.
- Actual B500 upload was an empty ZIP; T6/T8 and live left/right extraction remain unresolved. Windows PowerShell, native API and actual B500 validation pending. No Excel, Tool Sync or GLB engine changes.

## 9.19.71 — Workshop inventory and preparation (TEST)
- Stable grayscale machine palette and one-click variation; original tool CAD materials unchanged.
- Full native inventory filter and independent T/P labels; missing geometry remains listed.
- Thumbnail zoom buttons, reset and native cutting-edge/compensation point selector.
- Read-only compensation point and description extraction for exact source document references.
- B500 offline evidence: 21 tools, 13 used, 20 turret, 1 magazine, 18 turret candidates; T6 and T8 unresolved. 14 cutting-edge origin frames available.
- JavaScript syntax and five Node regression scripts passed; browser execution blocked by policy, Windows/live point reading pending.

## 9.19.70 — native GLB display (TEST)
- GLB tool meshes validated by source bounding box, no STL vertex coincidence requirement.
- Native BLEND colors and opacity retained; exact position indexing preserves triangles.
- Native tool-only display; machine/environment STL retained. Bounds are a preview check, not physical mounting validation.
- Two dense models exceed 421k triangles each; existing combined scene limits remain.
- Node loader tests and real B500 embedded assets validated; browser and Windows tests pending.

## 9.19.69 - Native GLB returned options (TEST)
- Use GetExporterOptions and ExportWithOptions for GLB, matching the successful Windows probe.
- Keep existing STL alignment checks, STEP, mounting and Excel behavior.
- Windows integration and native tool colors remain to be verified.

## 9.19.68 - GLB export diagnostics (TEST)

- Attempt native GLB before STL for all document categories.
- Record complete native exporter inventory and per-document errors.
- Preserve STL reference and existing mounting, Excel, and viewer guards.

## 9.19.67 - Native GLB (TEST)

- Replace the uncolored native 3MF export with licensed native GLB tool export. Direct static GLB decoding, named node/material groups, embedded offline payload and explicit coordinate validation. Keep original GLB files for exchange and STL fallback; STEP optional.
- Preserve mounting, measurements and unified Excel image export via the existing shared rendering pipeline. No native writes or new runtime dependencies.
- GLB regression fixtures cover unit/axis and nested node transforms, material colors, malformed/unsupported data, shared assets and fallback. Native Windows exporter remains pending.

## 9.19.66 - Native CAD colors (TEST)

- Licensed 3MF tool appearance export; matching native triangle colors carried through browser and PNG. No geometry replacement.
- Native color groups support manual override and saved views.
- B500 visual holder matching accepts the same CAM document family across revisions, still requiring unique bounds/count and machine frame evidence.
- Added Windows 3MF fixtures; live exporter/compile verification pending.

## 9.19.65 - Behavioral regression fixture repair (TEST)

- Check current primary CAM labels and real Studio action.
- Independently test duplicate-PDM and occupied logical-position guards; no production guard changes.
- Use document-scoped, value-equal native ID test doubles for editor selection and ownership, including foreign-CAM rejection.
- Preserve exit status in Run-Tests.cmd. No changes to native mounting, colors, Excel or Tool Sync execution.
- Windows PowerShell suite not executed in the packaging environment; status Needs verification.

## 9.19.64 - B500 holder preview and Windows check repairs

- Revision-scoped B500 environment holder candidates T1/T2/T3 included at original coordinates; no native attachment verification.
- Dictionary property access, current feature markers and BOM-free CMD launchers.
- Visible dossier version; native cutting resolver and Excel template files unchanged.
- Windows and new native cutting evidence still pending.

## 9.19.63 (test)

- Route Shape and Revolution Section publications to their matching native getters; skip Function Use enumerations.
- Read direct SmartObject element references, retain native return type, members, errors and attempted inherited links.
- Only use unique local native occurrences for source-frame shape signatures. No inferred coloring.
- Capture 2D sketch vertices, profile and section membership, sampled curves and available plane frame. No assumed revolution axis or reconstructed cutter volume.
- Preserve mounting, tool colors matcher and unified Excel export unchanged. PowerShell fixture and live Automation validation required.

## 9.19.62 (test)

- One normal HTML Excel export; recovery paths separated.
- Append prepared montage sheet to selected template workbook without changing original worksheets or styles.
- Reserve image anchors even when native preview missing; use HTML or native PNG fallback and warn if unavailable.
- Correct recovery HTML module embedding. Native mounting, cutting extraction and Tool Sync unchanged.

## 9.19.61 (test)

- Read native CuttingShape / CRS / CARS / holder publications in existing source tool documents; save Workshop-cutting.json.
- Use unique closed-mesh signature matches to native shape bounds and volume for candidate colors. Gray for unresolved roles; manual overrides retained.
- Collect sketch-local evidence if available; no fabricated axis or stock-removal solid.
- Preserve turret and Excel engine; new live Automation tests pending.

## 9.19.60 (test)

- Native turret candidate preview on import for supported evidence; unverified geometry remains clearly marked.
- Per-region tool colors with manual override, prepared view and Excel capture.
- Explicit operation hole diameter/depth extraction, independent of cutter and correction values.
- Existing Excel templates unchanged. Windows and live native extraction tests pending.

# v9.19.59 — Direct HTML Excel export

v9.19.59 — Direct HTML Excel export / restoration

- Native dossier generation uses selected compatible Excel template, or Atelier Pro v5.3 when no compatible template is selected.
- Exporter Excel at the top of the HTML downloads a new XLSX with the current prepared tool images. The original workbook cells, formulas, template layout and non-generated images are preserved; generated drawing sizes are fitted uniformly.
- Images Excel remains for prepared montage PNGs and legacy Windows workflow. Native dossier requires original template-generated workbook for direct export; portable ZIP-only reports have no such workbook.
- Existing native dossier recovery: extract original dossier ZIP; run Restore-Workshop-Excel.cmd and choose its folder. New workbook and HTML are written beside original; no TopSolid API or connection. The restore defaults to Atelier Pro v5.3. You can specify -TemplatePath and -DossierFolder using Restore-Workshop-Excel.ps1 directly. It does not import unsaved browser edits; save prepared HTML first if needed.
- No mounting logic or physical tool/spindle transformations changed. Latest B500 evidence: 20 tools, 19 turret, 14 resolved pocket associations, zero verified transforms. Two part occurrences still have unresolved holder associations.

## 9.19.58 — Frame alignment and exact prepared Excel images (TEST)

- Geometry inventory includes unused native CAM tool instances (bounded at 250) separately from operation-linked report rows. Native logical T/P descriptions are shown by exact element ID, not PDM-name joins.
- Read native document frames and published tooling-system frames during export; convert origins from m to mm. B500 station aliases are based on the earlier VERICUT XML and matching machine document revision/element IDs/matrices, not on assumed spacing.
- Manual native-frame alignment uses destination × inverse(source), supports repeated reference placements, preserves source meshes, and excludes the unverified raw CAM environment from the comparison scene. This is a preparation preview, not automatic physical mounting; axial/radial choice, nested holders, insertion, spindle attachments and machine pose remain unverified.
- Latest explicit tool capture, saved single-tool view or edited miniature supplies the Excel image. Exact PNG persisted in prepared HTML. Unused inventory rows are not sent to the existing Excel template engine.
- No Tool Sync, CNC editing, original Excel template or deployment changes. Windows native inventory/frame collection and workbook execution pending.

## 9.19.57 — Native mounting evidence (TEST)

- One revision-scoped attachment inventory for magazine, turret and spindle tool roles.
- Native occurrence definition matrices preserved independently from source matrices; candidate comparison only, explicit action, no automatic mount.
- Full native CAM and source document identities; duplicate source definitions remain separate instances.
- Native export emits Workshop-mounting.json; old v0.7 ZIPs and probe TSV import reuse the same engine.
- No Tool Sync, Excel template or CNC data changes. Native Windows tests pending.

## 9.19.56 — Assembly scene separation (TEST)

- Source CAM environment is the default visible scene; independent machine, tool and reference documents are available in the tree but hidden until explicitly selected.
- Split disconnected mesh regions by exact shared triangle edges; preserve triangle coordinates and physical repeated occurrences, without inventing CAD roles or spindle assignments.
- Stable native PDM identity and tool-source cache; exact duplicate reference STL detected after export and excluded from scene catalogue. Original generated reference files remain available.
- Existing Excel templates, Tool Sync and face picking remain unchanged. Actual pocket mounting transformations still require native mounting probe results.

## 9.19.55 TEST - Face picking and navigation

- Unified main viewport: left click selects, left/middle drag orbits, right drag pans, wheel zooms; works during and after dimensions.
- Blue hover and orange selection on connected planar mesh patches; surface normals used for parallel-plane distance. Escape cancels selection without deleting measurements.
- Cached screen projection, throttled hover, cheap hit-test rejection, overlay canvas resized only when required. Transient highlights excluded from print images.
- All components remain listed; unmounted source tools initially hidden in setup scenes, not assigned fabricated turret positions.
- Existing source geometry, Excel templates and transfer workflows retained.
- Browser CPU tested; WebGL, Windows and native TopSolid integration pending.

## 9.19.54 TEST - Unified Workshop Studio

- One native CAM / portable ZIP / prepared Excel menu, one maintained viewer.
- Direct ZIP-to-dossier navigation; obsolete independent renderer removed.
- Single component tree; all available source meshes visible at zero offsets.
- Per-component color, transparency and saved appearance; true-ratio miniatures.
- Shared CPU painter for thumbnails, cards and main canvas; GPU path retained.
- One normalized workshop row snapshot feeds HTML and existing Excel templates.
- Prepared image bundle matches source run and native asset IDs; no geometry or
  numeric values overwritten. Fixture views exported separately as PNGs.
- Native reference dedup by document ID; logical tool instances preserved.
- Existing direct Excel, Tool Sync, PDM, transfer and NC behavior preserved.
- Browser tests passed; Windows native/export and GPU validation pending.

## 9.19.53 TEST - Workshop preparation and printable 3D dossier

- Interactive CPU tool and reference miniatures; persistent mini orientations.
- Document-only multi-asset compositions with visible objects, translations,
  rotations, automatic spread and saved named annotated print views.
- Point and parallel-facet plane distance, labeled mesh dimensions, tool cards.
- Print current scene or full dossier, export standalone prepared HTML with
  saved scene and tool annotations. Keep original CAM and geometry untouched.
- Atelier Pro v5.3 tool index and native-order operation layout with separate
  feed units, radius and compensation fields where explicitly sourced.
- Retain native STL/STEP and legacy ZIP coverage; no STEP conversion added.
- Browser tests passed; Windows live TopSolid, WebGL and Excel pending.

## 9.19.52 TEST - Professional offline workshop dossier

- Quaternion trackball orbit, pan, fit, side/bottom views and synchronized CPU/WebGL projection.
- ZIP sidecar display meshes verified by source SHA256, native STL reader, cache import, standalone HTML dossier from ZIP.
- Full report structure: grouped operations, searchable tool cards, source thumbnails, assembly cards, native machine and frame metadata when available, export coverage and print styling.
- Richer selected-CAM report payload; missing Excel/legacy export does not block HTML generation.
- STEP-only ZIPs without a matching mesh remain metadata-only; no generic STEP tessellation included.
- No Tool Sync or transfer behavior changes; Windows/TopSolid verification pending.

## 9.19.51 TEST - Interactive workshop documentation

- Add selected-CAM offline dossier and standalone VMILL ZIP inspector.
- Discover licensed native STL/STEP exporters by file extension; reuse current CAM session, retain original source geometry and report unsupported files.
- Use existing VMILL renderer, local STL parser and native PNG preview generator. All operation links require unique native/PDM evidence; no guessed mounting.
- Add standard workbook geometry preview sheet and reuse tool thumbnails in compatible templates. Existing report and transfer workflows remain unchanged by default.
- Browser tests included in development verification; Windows compile, native STL availability, geometry fidelity and live CAM tests remain pending.

## 9.19.50 TEST - Scoped master transfer

- Permit verified selected master turret tools with unrelated identified T/P occurrences; keep destination and incomplete-inventory guards strict.
- Include unresolved master occurrences in designation/PDM checks, grid census and fingerprints.
- Move rejects Add proposals first; check both move stations for master scope.
- Copy/paste preflight reads target operation links by exact document identity without requiring target foreground; keyboard dispatch still verifies active CAM.
- Native UI and Windows tests pending. No new writes or automatic save.

## 9.19.49 TEST - Native transfer inventory guard

- Exclude only exact, unique, verified virtual occurrences from the native Copy/Move unlocated guard; retain physical unknown, ambiguity and incomplete inventory blockers.
- Detailed preflight messages by CAM side, count and position; preserve comparison on early copy refusal.
- Apply same checks at post-paste verification. Legacy Library Add unchanged. Windows and live tests pending.

## 9.19.48 TEST - Native copy and move

- Experimental automatic Tool Manager row checkbox selection, guarded Ctrl+C / Ctrl+V, clipboard sequence and focus validation; native confirmation/acceptance stays manual.
- Verified live preflight and post-paste pocket, revision, reported mounting and operation-link checks. No automatic undo for native UI paste.
- Guarded native same-carrier single Move into a verified empty pocket using SetToolInPocket; rollback on mismatched occurrence, reported mounting, other pockets or operation links.
- Repeated required master PDM instances are Add proposals rather than false conflicts; duplicate designation row selection remains blocked until exact mapping is proven.
- No automatic save, replacement or guessed articulation writes. Windows regression and live validation pending.

## 9.19.47 TEST - Native Tool Manager handoff

- Two explicit native Tool Manager launch buttons for master and destination; operator copies/pastes and accepts manually. Verify active CAM before invocation, invalidate old plan.
- Display Tool match rather than implying full mounting equivalence. Calculated ShankDistance is not articulation displacement. Library Add remains experimental, not native copy.
- No automatic clipboard actions or pocket mapping. Windows runtime tests pending.

## 9.19.46 TEST - Scoped mounted editor probe

- Identify exactly one visible Components dialog before reading field values.
- Capture raw UIA hierarchy, labels, bounds, handles, and value/range patterns.
- Refuse broad process-wide value capture; retain manual target binding and existing Add safeguards.
- Live Windows validation pending.

## 9.19.45 TEST - Faster Add and editor ownership

- Fix unreachable C# catch blocks in the optional busy indicator; avoid null process module paths at startup.
- Build a fresh document-local element index once per pocket fingerprint phase; keep every pocket and operation-link check and rollback. Log elapsed Add stages.
- Allow reverse exact constituent proof from the selected native tool creation operation when ancestor traversal cannot find it. Never match by names or tool numbers. Manual UI probe remains the fallback. No new automatic writes.

## 9.19.44 TEST - Native magazine pockets

- Permit guarded single Add for verified magazine stations without T/P labels.
- Manual editor physical-pocket fallback; disable editor for empty rows; show Add blocker.
- Turret/spindle filter label reflects generic toolholder category.
- BETA 1250 regression fixture; live and PowerShell validation pending.

## 9.19.43 TEST - Large pocket inventory

- Raise read-only pocket inventory capacity from 256 physical / 1024 total to 4096 physical / 16384 total for live and saved setups. Keep all records; no silent truncation. Errors report actual counts.
- Keep original automatic Add size envelope and all native identity, coverage, rollback and mounting checks. Large setups remain preview/manual-editor only.
- Invalidate stale destination rows on failed comparison. Add capacity and 1101-pocket comparison regressions. Windows PowerShell and live TopSolid verification pending.

## 9.19.42 TEST - Native mounted tool editor handoff

- Experimental manual editor for a single destination occurrence: prove current CAM, native PDM revision, position, tool creation operation and exact TopSolid selection before invoking the documented command. No automatic selection, value write, accept, save or transaction spanning the UI.
- Read-only Windows UI Automation control export, scoped to the connected TopSolid process, for known mounting controls; missing IDs are reported via candidate metadata. No UI setter or keyboard simulation.
- Lock comparison/actions while editor session is active; after manual acceptance/cancellation, refresh by native position and identity, report measured fields, invalidate comparison and require recompare. Does not certify offsets, operations or collision safety.
- Guarded Add unchanged. Live TopSolid selection, command and accessibility behavior unverified.

## 9.19.41 TEST - Joint property evidence

- Before/after v9.19.40 exports show unchanged mounting readbacks and six changed toolpath metrics on T15 (native 8165).
- Inspect actual joint-driving / prismatic elements and parent operations with documented typed IElements getters, CAM parameter readbacks, units, and explicit error reporting.
- Preserve existing diagnostic schema and add jointElementEvidence. No new writes; Add mismatch guard unchanged.
- PowerShell and live TopSolid verification pending.

## 9.19.40 TEST - Mounted articulation evidence
- Remove attempted write to calculated SortieQueueOutil (ShankDistance). Retain strict final stick-out and angle readback; rollback on mismatch.
- Add independent read-only destination mounting diagnostic with native tool parameter metadata, related joint element ownership, kernel parameter candidates and loaded API signatures. No reflected invocation or new TopSolid writes.
- Actual articulation setter remains unverified. Capture before/after a manual edit on the same disposable CAM. Windows runtime tests pending.

## 9.19.39 TEST - Mounted indexing and orientation
- Read AngleIndexationOutil, AngleOrientationOutil and AngleInclinaisonOutil from native tool occurrences; retain zero separately from missing evidence.
- Compare angles separately from PDM identity and stick-out; export desired/current angles in draft plans.
- Guarded single Add attempts exact writable Real angular parameters in radians, then validates all angles and stick-out before commit. Unknown or rejected values roll back; no auto-save or move/replace.
- Added sanitized master CAM angle fixture and regression cases. Windows PowerShell and live API validation pending.

## 9.19.38 TEST - Adjust mounted stick-out before commit

- Separate loaded identity/position/revision validation from mounting length.
- Attempt exact SortieQueueOutil write only for an unambiguous writable Real parameter on the mounted occurrence; convert mm to metres.
- Re-read identity, position and stick-out before commit; rollback on any mismatch or unsupported write. No manual override, automatic save, move or replace.
- Live writability is not yet verified; PowerShell and TopSolid tests pending.

## 9.19.37 - Guarded single Add + compact Excel dimensions (TEST)

- Atelier Pro v5.3 operation dimensions: mm in both headers, numeric milling/drilling diameters without redundant Ø or mm, explicit R for turning radii. Keep original templates unchanged.
- Preserve numeric correction readbacks, correct thread-mill type classification, and use exact native occurrence nose radius when the tool-function value is missing. Unavailable data stays blank.

- Reads nested pocket owners only when a native chain reaches a known carrier; no T/D arithmetic.
- Apply one Add (TEST) requires one queued live Add, complete inventory and zero unresolved destination tools. Existing global safety gate is unchanged. Current B500 fixture still blocks Add until those six locations are proven.
- Reopens/rescans both CAMs, checks native IDs, typed PDM, exact revision and stick-out; uses documented IPockets.LoadToolInPocket inside a destination-only transaction. Verifies other pockets and operation tool links before committing; attempts rollback on failure. No automatic save, NC generation, replacements, moves or adjustments. Test on a disposable CAM copy first. Live Windows/TopSolid validation is pending.

## 9.19.36 - Workshop diameter and radius (TEST)

- Read native CAM machining diameter. Keep turning nose radius and correction radius separate from milling diameters.
- Upgrade the Atelier Pro v5.3 export columns without changing the source template.
- Add offline regressions. Live TopSolid and Windows PowerShell verification pending.

## 9.19.35 - Pocket inventory diagnostic (TEST)
- Export both compared CAM inventories with native pocket and carrier keys, CAM tool owner traces, inventory errors and comparison rows. Read-only; no transfer writes enabled.
- Windows/TopSolid validation pending.

## 9.19.34 - Master sync draft (TEST)

- Recover native all-versions PDM IDs, precise revisions and occurrence stick-out directly from CAM parameters. Same ID is not a conflict; differing stick-out is Adjust.
- Separate master intent (Add, Move/reassign, Replace/reassign, Adjust mounting) from execution; queue and export a non-executable draft.
- Keep verified-add safety gate unchanged. No native writes, T renumbering or operation relinks in this build.

## v9.19.33 - Compact Tool Sync and carrier filters (TEST)

- Native T/P display without duplicate single-tool prefix; raw pocket IDs remain in tooltips and plans.
- Independent visibility filters for turret, physical and virtual magazines, with counts and empty-slot filter.
- Retain virtual pockets for review, including known-owner fallback. Never queue virtual entries. Preserve unresolved physical-position guard.
- Regression fixtures for compact labels, filter combinations, empty virtual slots and transfer guard. Windows tests and live verification pending.

## v9.19.32 — Native logical turret position (TEST)

- Capture the explicit CAM occurrence `Pot` and turret carrier for each mounted/used native tool. Pair unique unlocated T/P positions side by side; same PDM remains Review, different PDM is Conflict. Duplicate/missing evidence remains individual Review rows.
- Physical pocket keys remain separate. Annotate verified physical inventory by exact local tool key only. Sort native T/P labels numerically; raw physical POT numbers no longer subtract 100. Siemens D101/D201 are correction numbers for main/counter spindle, not physical pocket IDs.
- Never queue logical-only rows or any addition with unresolved destination positions; no live writes. Keep queue disabled when changing filters.
- Regression fixtures based on the two B500 Inspector exports. Windows PowerShell and live TopSolid verification pending.

## v9.19.31 — Natural turret pocket display order (TEST)

- Sort the Tool Setup comparison grid by natural turret station number: T1-P1, T1-P2, T2-P1, ... and B500 POT 101, POT 102, ... rather than by the arbitrary TopSolid pocket enumeration order.
- Keep native `UNLOCATED / SOURCE` and `UNLOCATED / TARGET` T1/T2 instances visible next to their respective display-number groups rather than placing them after all physical pockets. Sorting is for presentation only.
- Preserve actual native pocket IDs, CAM tool ElementIds, duplicate-tool review, filter and queue guards. **POT 101 sorting near T1 does not imply POT 101 is a verified T1/P1 pocket.** No writes enabled.
- Added deterministic offline regression fixtures for numeric order, double-tool positions and a display-only safety boundary. Windows PowerShell 5.1 and TopSolid live verification are pending.

## v9.19.30 — Turning nose radius in CAM operations (TEST)

- Fixed missing `R bec` in the Operations worksheet: the turning radius was already present in the Tools export, but the operation-row model omitted it.
- Propagate explicitly published TopSolid turning-tool `RayonBec` by exact CAM tool instance link (ElementKey + CAM identity, or a uniquely confirmed PDM + T fallback only when native keys are unavailable).
- Never confuse nose radius with tool compensation diameter or infer a radius from a tool name. Distinct native T1-P1 / T1-P2 instances cannot inherit each other's radius.
- Add `RayonBec` to technical Operations CSV/XLSX, and `operation.nose_radius` template placeholder.
- New optional Atelier Pro v5.3 Excel template adds `R BEC mm` after `OUTIL`; v5.2 and other layouts remain untouched.
- Offline test fixtures cover verified same-instance mapping, wrong instance, foreign CAM, milling, unresolved unit and generated v5.3 output. ZIP/template XML inspected; full Windows PowerShell 5.1 and live TopSolid tests remain pending. No pocket writes.

## v9.19.29 — Feed test module import fix (TEST)

- Fix headless `Tests/Run-Tests.ps1` to parse and dot-source
  `Modules/Excel-Template-Export.ps1` before testing
  `Get-TsmOperationCuttingSummary` and `Get-TsmOperationTemplateMap`.
- Application already loaded the template module; no CAM metrics, Excel
  rendering, tool pocket sync or TopSolid functions changed.
- Bump only the single application version constant to `9.19.29`.
- Offline static verification and ZIP integrity performed; full
  Windows PowerShell 5.1 regression suite still requires local execution.

## v9.19.28 — Find projects and CAMs in Tool Setup (TEST)
- Added independent **Find project** and **Find CAM** controls to both master/source and destination rows. Filters search project names, CAM names and paths (case-insensitive) without scanning PDM on every keystroke. Press Enter in a project search to select the first visible project; selecting a project lazily scans its CAM inventory once with existing per-project cache.
- Preserves current project/CAM selection when it still matches; clears the comparison and queued transfer plan if filtering removes an active selection. Reversed direction and Use CAM tab selection clear search filters before selecting exact documents. Saved masters disable source searches.
- Keeps the pocket list Find, hide-empty/virtual filters, multi-tool checks and PREVIEW ONLY write boundary unchanged.
- Offline source/ZIP checks only; PowerShell 5.1 and TopSolid runtime behavior remain to be verified.

## v9.19.27 — Dual-tool CAM reconciliation + Atelier Pro v5.2 (TEST)
- Fixed a visibility hole in Tool Setup: a physical turret station may contain two independently instantiated CAM tools with the same T number and PDM document. Cross-check both `CamDocuments.GetTools(doc,false)` (mounted) and `GetTools(doc,true)` (used) against every `Pockets.GetTool(pocket)` native ElementId. Never deduplicate by T or PDM.
- Any CAM tool instance not found in a verified physical pocket is shown as `UNLOCATED / SOURCE` or `UNLOCATED / TARGET` with a Review status, native ID, and available T-number hint. It remains visible with the Turret-only/Hide-empty filters. No sub-pocket (P1/P2) is guessed.
- If destination has unlocated tools or inventory enumeration fails, queueing additions is blocked. Cross-project scopes and existing occupancy conflicts remain guarded. No live CAM write is enabled.
- Added Atelier Pro v5.2 beside v5.1: wider manufacturer-reference column and tool preview, taller tool rows, image-size cap expanded from 74 to 95 pixels when the worksheet row is tall enough.
- Added regression fixtures for dual native T1 instances with identical PDM IDs and fail-closed target inventory, plus Excel template discovery.
- Static checks and ZIP/XLSX integrity only; Windows PowerShell 5.1, TopSolid live pocket readback and actual Excel-generated report validation remain pending. No sync writes.

## v9.19.26 — Pocket filtering and multi-tool turret stations (TEST)
- Tool Setup has Find, Hide empty on both (default), Show virtual for diagnostics (default off), and Turret only (auto when all populated nonvirtual stations belong to toolholders).
- Scan records every tool returned by native IPockets.GetTool for a physical station, with separate verified PDM identities. Same two-tool station with the same PDM IDs is Review (orientation/position unverified); different tools Conflict; unmatched multi-tool positions Blocked.
- Names that collide across distinct native pocket IDs are listed separately and flagged ambiguous; no cross-CAM sub-pocket assignment is guessed.
- Source and destination tool names are shown on separate lines within a turret station. Queue all safe now only uses currently visible eligible single-tool rows; filters never modify the underlying CAM scan.
- Physical turret/toolholder enumeration takes precedence over the machine-wide fallback; explicitly named virtual-magazine pockets are excluded from live snapshots. Saved older snapshots are supported.
- Preview-only: no live TopSolid pocket edits, tool replacement, or PDM writes; Windows PowerShell and native multi-tool behavior require live testing.

## v9.19.25 — Cross-project master CAM and independent destination selection (TEST)

- Tool Setup now has two independent PDM project + CAM selectors. Choose master/source from one project and destination from another, without replacing the main CAM tab's scanned project or CAM list.
- Defaults the destination to the selected CAM on the CAM tab when its PDM project can be identified. "Use CAM tab selection" restores that target; "Reverse direction" swaps live sources/destinations.
- Saved master setup JSON can be loaded as a source independently of current projects; "Use live source" returns to live browsing. A saved setup cannot be reversed into a writable destination.
- Source and destination project labels are preserved in an unapplied transfer plan. Machine mismatch, same CAM ID, occupied/conflicting pocket and unverified tool identities stay blocked.
- Project CAM list is lazy-loaded and cached within the dialog, with manual Refresh; PDM browsing does not call `Pdm.OpenProject` and never mutates the main CAM grid.
- Tool/pocket changes remain PREVIEW ONLY; source and target CAMs may be opened by TopSolid during pocket inspection. No live pocket mutations or deployments.
- Offline source diff, ZIP integrity, and static safety guards checked. **Windows PowerShell 5.1 and live TopSolid PDM/pocket enumeration are not verified.**

## v9.19.24 — Pocket multiselect + visible CAM scan progress (TEST)

- Added read-only queue for one, multiple checkbox/selected, and all safe empty-pockets from a CAM comparison; conflicts, unknown PDM identities and occupied destination pockets are blocked.
- Export versioned `tsm-pocket-transfer-plan-v1` JSON with `PREVIEW_NOT_APPLIED` status. No live `SetToolInPocket`/`LoadToolInPocket` calls.
- New independent busy window for CAM Open/Inspect and pocket source/target reads. CAM operations update progress by count; list and Excel export keep their existing progress messages.
- A failed CAM operations enumeration now fails closed instead of marking a partial scan as successful.
- Native TopSolid automation stays on its existing STA, avoiding cross-thread service calls.
- Windows PowerShell 5.1 + TopSolid runtime behavior requires user verification.

## v9.19.23 — Atelier Pro compact components (TEST)

- Removed redundant insert designation from the mounting column when its verified manufacturer part number is present in the adjacent reference column.
- Retained the insert name as a fallback when TopSolid supplies no component reference.
- New Atelier Pro v5.1 template clarifies the two headers: physical mounting/support versus component manufacturer references.
- No changes to TopSolid writes, CAM scope, pocket sync, feed parsing, or image placement.
- Added regression assertions for both verified and missing supplier data.
- Requires Windows PowerShell 5.1 and Excel/TopSolid live validation; offline package checks are not proof of live behavior.

## v9.19.22 — Tool Setup / Pockets prototype (TEST, read-only)

- Added CAM > Tool Setup / Pockets window with Source CAM, Destination CAM, Compare setups, Load saved, Save source setup.
- Reads real machine magazines/turrets and pocket occupancy through the native TopSolid 7.20 CAM API, independent from operation-used tools.
- Portable `tsm-tool-pocket-setup-v1` JSON snapshots keep tool PDM identity, machine/carrier/pocket names and source CAM.
- Empty CAM shows Add suggestions; existing CAM shows Match, Conflict, Keep and Blocked; duplicate pockets, unknown PDM links and machine mismatches fail closed.
- Does not change TopSolid CAM files, PDM, NC files, or machine pockets. Applying changes needs a later Windows/TopSolid validated write phase with explicit review, backup and readback.
- Preserves v9.19.21 native F / fz / Vf extraction and regression tests.

## v9.19.21 — Native feed accuracy (TEST; Windows/TopSolid validation pending)

- Fixed CAM parameter matching: feed values come ONLY from exact `@CuttingConditions|NCOperation` TopSolid parameters (not `FzLocked`, chip-breaker parameters, secondary feeds, or `FeedrateMax`).
- Reports and operations grid now distinguish `Vf` in mm/min, `F` in mm/tr, and `fz` in mm/dent. Empty/zero feed fields remain blank when not meaningful.
- Read the tool-spindle `SpindleRate` directly for rotary milling operations instead of deriving `S` from `Vc` and an unrelated nominal diameter. No guessed constant RPM for CSS turning.
- Added `FMmRev` in structured Excel and CSV, compact workshop summary, HTML report, and read-only Inspector.
- Added exact matching and readback regression fixtures based on `NAS B500 V2` Inspector. No TopSolid mutation or scanner concurrency changes.

## v9.19.20 — Native CAM component identities (TEST; live TopSolid unverified)

- Fixes component extraction from CAM Tool.ComponentInsert*, ComponentToolBody, ComponentToolHolder PDM parameter groups.
- Preserves independent insert/body/holder manufacturer and supplier references. No supplier identity copied onto the parent tool assembly.
- Updates Atelier Pro v5 rendered workbook with insert/body identities, component references, true nose radius and verified tool projection. No template layout or source CAM mutation.
- Adds an offline component regression fixture and JSON diagnostic validation.

## v9.19.19 — Atelier Pro v5 (TEST, not live-verified)

- Added a professional, compact Excel layout with the earlier dark report header.
- One bounded-height tool row per assembly: thumbnail, identity, unified turning/milling geometry, insert/holder, verified manufacturer reference and operation count (without verbose operation-label wrapping).
- Operations have their own compact sheet with readable program, tool, Vc/S/Vf, direction and compensation columns. The original CAM order is preserved.
- Milling diameter is displayed from PDM when present; a missing PDM diameter may be filled only by positive, consistent measurements from strong operation→tool links within the same CAM, marked `Ø CAM`. Ambiguous/mismatched values remain missing.
- Preserved the Standard technical Excel export and earlier v3/v4 templates. Reduced thumbnail scaling to fit inside each preformatted Excel row.
- Added offline test coverage for linked-diameter consistency, mismatched same-T tools, turning/milling summary labels and v5 template rendering.
- This release has not been executed on Windows PowerShell 5.1 or validated against a live TopSolid session.

# v9.19.18 CAM Numeric Correction Diameter Readback TEST - 2026-11-24

- For the exact selected CAM operation parameter, attempt TopSolid CAM
  `IParameters.GetValue(ParameterId)` on `Real`, or `GetValueBoundValue`
  on `Bound`. Use `SmartReal.Value` only if present and `UnitType=Length`.
  Convert SI metres to millimetres without dropping the sign. Keep the original
  expression and readback status in CAM details and selected-CAM Inspector.
- Show an unresolved formula as `—`, not an invented diameter. Unknown units,
  nullable values, API errors and ambiguous parameter matches fail closed.
- Existing CAM isolation, operation order, Tools/NC/STEP, and Excel templates
  remain unchanged. No TopSolid write APIs or new threads introduced.
- Offline fixtures cover resolved Formula, unresolved Formula, incorrect unit,
  and negative Bound values. Live Windows/TopSolid readback remains necessary.

# v9.19.17 CAM Native Labels + Read-only Inspector TEST - 2026-11-24

- Resolve machining direction and compensation enum codes through the **installed
  TopSolid API's native localized enum table**, not fixed 1/2 assumptions.
  Unresolved numeric codes are marked '(à vérifier)', never silently guessed.
- Display Boolean options as Oui/Non; show formula references as 'Formule' in
  compact operation grids, with the untouched original expression in details
  and the inspector snapshot.
- Export a read-only, selected-CAM diagnostic JSON from Diagnostics. Captures
  verified operation-to-tool links, full raw operation parameters, actual
  manufacturer/part-number sources and tool/insert/holder function text. It
  refuses a stale/mismatched CAM selection and excludes mounted inventory.
- Keep the existing selected-CAM Excel export and all TopSolid write/editing
  paths unchanged. Scanning stays on the existing STA: no unverified worker
  process is introduced here.

VALIDATION: static guards and package integrity tested offline only. Windows
PowerShell 5.1, TopSolid enum readback, snapshot export and real Excel report
are NOT verified. Run source/tests on the target PC and compare TopSolid UI.

# v9.19.16 CAM Technology + Manufacturer Provenance TEST - 2026-11-24

- Add the operation's machining direction, compensation method, correction
  diameter, compensation-code option and no-extra-fillet setting to the model.
  Read by exact API simple/localized names; prefer the @Strategy category.
  Values are copied from TopSolid, not converted to imagined G-code.
- Display key compensation values in the CAM operation grid and detail pane,
  and export them to the Standard Excel data sheet and selected templates.
- Expose main tool PDM manufacturer and manufacturer part number as columns.
  Capture insert/holder component manufacturer, part number and manufacturer
  reference separately, preserving the component PDM identity in diagnostics
  and in Atelier Essentiel's source/reference field.
- Refresh operation technology readback after using the feed/speed editor.
- Keep v9.19.15 selected-CAM isolation, Tool/Operation matching and all other
  TopSolid/NC/PDM/STEP modules unchanged. No TopSolid writes added.
- Regression fixtures added for exact `CompensationMethod@Strategy`, ambiguous
  name fail-closed behavior and component manufacturer provenance.

VALIDATION: offline static checks and XLSX structure inspection only.
Windows PowerShell 5.1, real TopSolid values and Excel opening are NOT tested.

# v9.19.15 CAM Identity Isolation + Essential Report TEST - 2026-11-23

- Fix regression: selecting a different CAM set CamCurrentRow, making the
  snapshot cache eligible to reuse previous CAM tools/operations incorrectly.
  Cache now depends on CamInspectedRow and is cleared on selection change.
- Scanning a new project can no longer re-add a previously selected CAM from a
  different project. Two different PDM IDs cannot match on displayed path/name.
- The Tools tab and Excel report use only tools confirmed by selected CAM
  operation-to-tool links; mounted/machine inventory is excluded. Unknown
  operation links remain unknown and are reported, never guessed from T number.
- Tools are identified by CAM PDM ID + native tool element ID. Shared T numbers
  and cross-CAM PDM references cannot silently provide another tool's image.
- Hide obsolete Used column on the operation-linked Tools tab.
- Add optional TopSolid_Modele_Atelier_Essentiel_v4.xlsx: compact two-sheet
  workshop report (80 tool and 180 operation slots; original raw technical
  report and previous layouts kept). No changes to TopSolid write/mutation APIs.
- Adds focused tests for stale selection, multiple T1 assemblies, foreign tools,
  exact native element matching and PDM identity protection.

VALIDATION: offline source assertions and OOXML package integrity only. Run
Run-Source-Check.cmd, Run-Tests.cmd, Run-Excel-Template-Tests.cmd and verify
live CAM selection on Windows before considering this a stable release.

# v9.19.14 CAM workshop + turning-data TEST - 2026-11-23

- CAM screen reorganized into only two action rows. Top: project lookup,
  explicit Open + scan, selected-CAM Excel report, file-based template picker.
  Bottom: grouped PROJECT and CAM maintenance actions.
- Export selected Excel report saves one user-chosen XLSX, not the entire
  project. Standard Excel is the safe default; templates selected by filename.
- Display every local .xlsx in Templates with compatibility status. Refresh
  uses fresh disk inventory; the originals are never overwritten.
- Recover turning parameters from PDM functions, CAM occurrence parameters,
  component functions and assembly child documents; include original values
  plus provenance in structured report sheets. Handle generic Complete Tool
  classifications and explicit French/English parameter labels.
- Tools tab gains insert, tool nose radius and holder columns. Original raw
  TopSolid values remain inspectable; unknowns are left blank.
- No TopSolid Automation object is moved to an unvalidated background process.
  Existing STA scanning shows progress and pumps WinForms messages between
  documents, but may still pause during a slow individual API call.

VALIDATION: static source/package checks only in this environment. Windows
PowerShell 5.1 parser, regression suite, real TopSolid CAM and Excel-open
checks are mandatory before considering this release verified.

# v9.19.13 Source Guard Fix TEST - 2026-11-23

Minimal correction of two v9.19.12 recovery packaging regressions reported by the Windows source guard:

- Replace the single empty catch in optional CAM Excel-template error logging with a best-effort WARN log.
- Use a strictly numeric runtime AppVersion (9.19.13) so the existing single-source-of-truth test matches.
- No changes to CAM/NC/PDM/TopSolid functions, layout, templates, or Excel report generation.
- Source-level guard equivalents and ZIP integrity checked offline. Windows PowerShell 5.1, Excel and TopSolid live tests remain required.

# v9.19.12 Recovery TEST - 2026-11-23

This release is rebuilt from the original full v9.19.10 archive, NOT
v9.19.11 Workshop Edition. The v9.19.11 WinForms redesign is reverted.

- Original TopSolid/NC/CAM/PDM workflows and their UI remain unchanged.
- Optional local Excel layout picker (Standard only by default; Refresh supported).
- Reuse the earlier Excel-Template-Export.ps1 with the XML namespace repair fix.
- Custom reports never replace the original full CAM XLSX/CSV files.
- A failed/missing custom template is reported and isolated; standard export survives.
- Tool report rows sort by numeric T; CAM operation sequence stays unchanged.
- Includes both the earlier detailed v2 layout and Atelier Clair v3.
- Original template files are not modified in place.

VALIDATION STATUS: portable ZIP structure/static assertions pass in Linux;
PowerShell 5.1 and live TopSolid/Excel execution still require a Windows test.

## v9.19.79 — Gamme Config TEST
- Separate offline preparation page (`Gamme-Config.html`) generated beside the unchanged dossier viewer; existing dossier can be reused with `Create-Gamme-Config.js`.
- Compact asset, tool and operation card lists; only the selected item's detailed live viewers are opened. Independently saved overall/detail/operation views.
- Manual role classification for exported assembly/reference assets, not an assertion of physical fixture identity.
- Operation-scoped custom points (optional source-frame XYZ in mm), multiple independent point/T/D mappings, mandatory source evidence; selected points only in operation preview.
- Existing embedded Excel template kept; configured tool images replace template images, plus sheets for prepared assemblies, operation previews, tool cards, points and D correctors. Template selection remains the existing desktop workflow.
- Broadened read-only CAM offset/point candidate capture with enum labels. Active native offset and custom geometry are not automatically resolved yet; live Windows verification required.
