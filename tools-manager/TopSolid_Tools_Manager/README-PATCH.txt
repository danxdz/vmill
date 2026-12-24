TopSolid Tools Manager — patch for Claude 9.19.100 (archive dated 2026-12-15)

Extract into the existing TopSolid_Tools_Manager application folder (the folder
containing Documentation, Modules, Tests, and CadBackend). Back up the files
listed below before replacing them. Do not delete the portable CAD runtime or
geometry cache. No new runtime or installation is required.

Changed application files:
 Documentation/Gamme-Config.template.html
 Documentation/Dossier.template.html
 Modules/Workshop-CamStickout.ps1
 Modules/Workshop-FinishedPart.ps1
 Tests/Test-WorkshopDetails.js
 Tests/Test-PreparationPatch.js (new)

For a fresh export: start the normal application, export the CAM dossier, open
Gamme-Config.html. Existing customized pages are preserved; use Modele par
defaut on a page if you want to restore the new default layout.

Optional: update an existing exported dossier without re-exporting its STEP
files. From the patch folder run in PowerShell:
  .\Apply-ViewerPatch-ToDossier.ps1 -InputFile 'C:\path\Gamme-Config.html'
This produces Gamme-Config.patched.html beside the original. The script refuses
unknown templates or an existing output file. Native metadata remains unchanged.
The script and ViewerPatch.json must remain together. Windows execution not
tested here; no change to the original dossier is necessary.

Changes: cube follows the live canvas; profile displays native source points,
operation profile uses the actual operation's point identities; if anchors are
missing, native stickout values and point names are displayed with explicit
limits, never fake arrows/coordinates. Native finished-part and stock assets
are now considered in preparation. Common STEP sibling branches are grouped
without modifying positions. Probable roles are not certified. Ambiguous CAM
stickout assemblies are skipped individually, with reasons logged. Finished
part export now records why native isolated geometry was not exported.

Validation: 22 JavaScript suites passed, original 64025 embedded JSON unchanged,
real STEP component hierarchy (4 fixture siblings) and preparation selection
checked in isolated JS tests. Native CAM data: 21 tools, 60 operations, 4 source
stickout anchors, 59 used points identified but 0 geometry bindings. Chromium
full offline dossier test blocked/timed out. Live Windows/TopSolid, GPU, PDF and
Excel end-to-end validation pending. Keep the existing app as rollback.
