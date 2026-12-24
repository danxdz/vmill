PORTABLE DRAWING EDITOR — Tools Manager

The Windows Python 3.13 / OCP 7.9.3.1.1 runtime is bundled in runtime/.
No global Python installation, TopSolid add-in, bridge or network download is required.
Runtime package versions and licences are retained with runtime/runtime-manifest.json
and the installed package metadata. The bundled CAD runtime occupies approximately 530 MB before extraction overhead.

1. Start Tools Manager normally. Its launcher starts the drawing worker silently.
   If the app was already open, run Start-Drawing-Engine.cmd once.
2. In Preparation or an operation, click + Plan / coupe CAO.
3. Choose the STEP source, axis, plan/section, section position in mm and direction.
   Click Creer la vue. Calculation is on demand, separate from native CAM extraction.
4. In the 2D view choose a dimension type, pick real CAD vertices/centres/arcs/lines,
   then click to place the label. Drag labels to reposition; use arrows for small
   adjustments. Suppr deletes the selected label. Annuler/Retablir undo/redo.
   Maj-drag pans; wheel zooms; Cadrer restores the whole drawing.
5. Each setup/operation view keeps its own dimensions. Duplicate/reorder/resize views
   with the existing card controls. Enregistrer configuration embeds views and edits.
   Publication and configured Excel page images include the edited dimensions.
6. In a 3D card, Coter 3D picks two points. Generating a CAD view first enables exact
   CAD vertex snaps for that STEP. Other surface picks remain labelled approximately.
   Drag the dimension text to place it; remove dimensions in the card's saved-cotes menu.

The worker listens only on 127.0.0.1:8766. It accepts uploaded STEP bytes, not file paths,
and has no TopSolid connection or CAD write commands. No Windows service is installed.
It is independent of the TopSolid bridge and the PartVeo server on 8765.
The saved HTML displays and edits already generated drawings without a worker.
Creating a new section or projection needs this portable worker running locally.
Sections are axis-aligned in the chosen source STEP frame. Source component filters
in the 3D preview do not alter the STEP used for a drawing. Source CAD coordinates
are not certified machine placement or tool active-point assignments.

The previous prepared-view CLI (cad_views.py, Run-CAD-Views.cmd) needed CadQuery and is archived in
  backups/cadquery-removed-20261215/legacy-cli (restore it together with the archived site-packages).
Those older SVGs display as before. Recreate a view to obtain editable CAD pick data.
Native STEP colour recovery remains in the browser converter. The separate older
step_appearance.py export pass is opt-in via enable-export-appearance.flag; bundling
this drawing runtime does not add that pass to every dossier extraction.

Validation: Test-Drawing.py exercises retained bores, analytic radii, both section
sides, XYZ views, unchanged STEP and HTTP request restrictions. Test-DrawingEditor.js
exercises dimension geometry, place/drag/delete/undo/redo, state isolation and SVG export.
Interactive browser/GPU review has not been completed.

Portable STEP rendering:
  prepare_render_meshes.py payload.json cache-directory
The app invokes this automatically using its bundled Python. step_render_mesh.py
reads XCAF colours/instances, CAD surface normals and sharp topological edges.
The cache key includes the original STEP SHA-256, backend and split mode. An
unchanged source reuses its pack; no native TopSolid call or installation occurs.
The single Studio renderer validates source hashes and never draws triangle wires.
Test-CadRender.py checks analytic normals, seam rejection, colours and locations.

Runtime (15 Dec 2026): scripts use OCP (cadquery-ocp 7.9.3.1.1) directly; CadQuery, casadi, nlopt,
ezdxf, fontTools, multimethod, runtype and numpy are no longer needed. VTK stays: the OCP binary links it.
Render output is identical to the CadQuery version; drawings match within the 0.05 mm sampling step.
