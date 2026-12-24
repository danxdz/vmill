TOPSOLID TOOLS MANAGER 9.19.100 — View composition patch (TEST)

REQUIRES the previous 9.19.100 Turret_Dimensions_Patch.
Extract into the existing application root, preserving paths. Replace the two
Documentation templates and updated tests. No runtime, original STEP, native
metadata or CAD backend changes in this patch. Generate a fresh dossier.
Use Modele par defaut on a page to apply new defaults to existing customized
layouts (this resets that page only). Save configuration before publication.

New: viewer menu (...) > Geometrie et taille > Ajouter une piece ou un outil.
Select an existing geometry in the exported dossier, then Ajouter. Each added
source supports XYZ translation (mm), XYZ rotation (degrees, around its source
bounds center), component opacity and independent view settings. The original
primary source remains unchanged. Sources with unverified common frames prompt
for explicit manual composition. Max 8 added sources, 1 million triangles.
This is documentary geometry, not a native CAM setup or collision check.
Exact CAD plans/sections remain single-source; multi-source views support
visual sections. Save the editable HTML to preserve added parts. Publication
uses the same configured rendering path; full export has not been rerun.

Defaults: named stock geometry in the main environment is ghosted; holder
blocks remain available in the tool list even when the station is not resolved.
Station focus uses unique source-instance evidence only. If P1/P2 share a
source and no exact assignment is available, both candidates are ghosted;
select a visible target manually. The source tool remains available separately.
New operation sheets: profile/stickout first, driven-point detail second,
iso next. No artificial markers for unresolved CAM points. Native stickout
values without verified endpoints remain text, including T7 70.222 mm.
Tool list thumbnails reuse saved view orientation and refit the thumbnail.

Counter-spindle placement: the source STEP itself contains displaced, sideways
part geometry. No verified current CS transform was found. The patch does not
move native source geometry automatically. For a documentary correction, hide
the original component and add the isolated source with manually verified pose.

VALIDATION: 24 JS suites passed, JavaScript syntax checked, actual latest
P500385 environment STEP imported independently using OCP (19 components,
373962 triangles); three named holder blocks and two explicit stock components
recovered by the new rules. Composition/rigid transforms, source preservation,
serialization and cache cleanup tested. GPU/browser visual behavior, Windows
TopSolid export and complete HTML/PDF/Excel output remain unverified.
