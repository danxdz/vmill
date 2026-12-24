Current working application — edit this folder in place.

13 December 2026

Canonical app: app/TopSolid_Tools_Manager in topsolid-harness. Stable dossier: outputs/OP1-Montage/Gamme-Config.html. Portable runtime, no add-ins or numbered duplicate releases.

Latest export diagnosis and fixes

The user's Dossier-20261213-150714-e31bba32.zip contained no CAM geometry variants and reported Native CAM tool composition failed. The Python child lacked permission to write composed STEP files. Composition now writes STEP to an in-memory stream; Windows PowerShell saves the returned bytes and binds the six assets to their tools. The exact app composition stage passed with all six captured native CAM assemblies, six saved STEP files and six tool links. Composer diagnostics are saved without embedded geometry in Workshop-cam-compose.log.

The 41.6 MB TopSolid log showed thousands of invalid casts from IsOccurrence on operation nodes. The mounting scan now filters actual supported geometry/CAD entity types before calling that getter, including an Entity suffix check. French PowerShell module strings now use UTF-8 BOM for Windows PowerShell 5.1.

Native documentation

- Fourteen tool stickouts are geometrically checked: eight source assemblies and six actual CAM component assemblies. CAM variants: T26 33, T40 40, T2 35, T5 39, T23 24, T29 22 mm. Each matches one native cutter-origin/holder-interface pair within 0.001 mm. Original STEP files are retained; source point views keep their publication scope.
- Finished part Pièce CN 1 is identified through CAM finish shape1657 and source revision 19_mvjzyvmevtbuzooec4cqxpdfdu&61_0_30. Preparation groups the native finished target and stocks first and shows the verified identity. The separate montage op2 reference is not asserted as the finished target by name.
- All ten operations retain their checked active-point bindings and selected-point views. No NC D number is inferred.
- Native result stock is an exact 47-face extracted snapshot. Its operation range and alignment to the montage are not certified. Eight native setup component identities are recorded; a CAM fixture assignment is not inferred.

Viewer

The common 3D viewer uses compact accessible icon controls, menus for views/points/rotation, and a live six-face orientation cube. Profile and isometric tool framing use native stickout axes. Saved manual camera states remain intact; Reset applies the new defaults. Stickout annotations contain only value and unit. No GPU/browser visual verification is claimed.

2D plans and sections

Drawing engine tsm-drawing/2 reads STEP bytes in memory, caches two imported shapes and up to 24 completed views (32 MB). The editor reuses completed, hash-matched drawings without HTTP. Sections default to exact section contours/hatching, avoiding full assembly cutting and HLR. Geometry behind the cut remains an explicit slower option. Projections retain HLR. The upgraded worker is running on port 8766.

Measured native geometry: direct result-stock section 0.136 s; finished target section 0.647 s. The cold live worker request including imports/startup took 3.015 s; repeating the same native stock section took 0.005 s. These measurements do not establish full-export time.

Validation

21 JavaScript regression suites, 156 PowerShell behavioral tests, Windows documentation fixtures, exact section area/hole/radius tests, drawing cache tests, six-face cube actions and all fourteen tool-axis tests pass. The main Tools Manager must be restarted once to load modified PowerShell extraction functions; HTML must be refreshed for viewer changes.

Remaining native investigations: per-operation stock history, explicit fixture assignments, fixture-to-STEP topology binding, B500/P1/P2 mounting transformations and detailed versus simplified cutter geometry. Missing supplier fields remain blank rather than inferred.

Speed changes (13 Dec 2026, evening)

- Dossier.html is written once; Gamme-Config.html is a file copy when both templates are identical (they are). Avoids re-encoding the ~141 MB payload a second time.
- Tool assembly component evidence (holders/inserts) is cached for one CAM inspection or export, so components shared by several tools are opened and analysed once. Cleared with CamPdmToolCache.
- Operation control points still read the full stored toolpath per operation (complete point usage requires it).
- PdmServerProxy.GetMessages cancellations in TopSolid.log are TopSolid's own PDM polling (seen when the debugger attaches/pauses), not Tools Manager calls. Restart Tools Manager and BRIDGE.bat after restarting TopSolid.
- Backup before these changes: backups/TopSolid_Tools_Manager-before-speed-20261213. Not yet timed live.

Fixes after OP10 export (13 Dec 2026, 22:40)

- Root cause of missing render quality/edges/colours in the OP10 dossier: no cad_render pack. prepare_render_meshes.py works on that exact payload (18/18 assets with cadquery 2.8.0 / OCP 7.9.3.1.1), so the failure was environmental. Work payload and cache now live in CadBackend\work (cad-render-cache seeded from outputs/.tsm-cad-render-cache); the bundled python.exe got WinError 5 creating folders in %LOCALAPPDATA%; native stderr no longer throws under ErrorActionPreference=Stop; outcome and errors are written to the session log ("CAD render: ...").
- Native stickout dimension default offset 28 -> 56 px (new exports; saved custom views keep their own).
- TopSolid.log: Parameters.GetRealValue is only called on parameter publications (was hitting PublishingPlaneEntity, 21 calls per export); mounting scan no longer calls GetOccurrenceDefinitionTransform on ShapeEntity (3 per export).
- Result stock exists only for the OP1 montage (manual native extraction bound in Data/ResultStock-bindings.json). The OP10 finished part was identified (native_source_checked) and is sorted first in the preparation list.
- Render pack confirmed working after restart (OP1, 23:28: 25 assets, 0 errors). Result stock: when the bound extracted-stock document is not open, it is now loaded from PDM by its exact id and used only if its current revision equals the bound one (was silently skipped after a TopSolid restart). Initial stock (StockOccurrenceEntity) is identified but never exported as geometry; not implemented.
- Initial stock (00:40): exporting the StockOccurrence definition document was WRONG (it is the setup document 'montage op2' whose STEP is the finished part, 336 faces). Replaced: the native CAM stock shape is measured from its faces (Get-TsmWorkshopNativeShapeEvidence: bounds + volume, CAM document frame, mm) and stored as native_setup.parts[].initial_stock_boxes; exact when face_count=6 and volume = box product. Viewer draws a block from those bounds ('Brut', dimensions on the card). Result stock: bound revision &3fa_0_0 is no longer the current PDM revision, so it is refused (strict binding).
- Size (14 Dec): 65 unused runtime packages moved to backups/runtime-unused-packages-20261214 (scipy, numba/llvmlite, matplotlib, PIL, trame, aiohttp stack, yaml, tzdata...; 303 MB). Runtime 1125 -> 822 MB. Checked with the same cadquery 2.8.0/OCP versions: render meshes, projections, sections and SVG run with those packages blocked. Restore = move them back into CadBackend/runtime/Lib/site-packages. CadBackend/work (render cache, ~237 MB) need not be zipped.
- Patch 15 Dec installed on the PC (07:50): tool PDM metadata reused by exact revision, result stock newer-revision rule, cube upright labels + 90-degree arrows. CadBackend OCP-only port applied 15 Dec 00:20 (runtime 509 MB). Not yet exercised by a live export.
