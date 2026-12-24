TOPSOLID TOOLS MANAGER 9.19.100 - DOSSIER RELIABILITY / INSPECTION

Cumulative incremental patch: includes the Unified Dossier Inspection patch.
Base: FULL_CLEAN_STARTUP_FIX, with or without Simple_Auto_ISO / Unified Dossier.
Close Tools Manager and extract into the application folder (Modules and
Documentation are immediately inside it). Run Check-Startup.cmd and restart.
Generate a new dossier; previously generated HTML files are not changed.

- During 3D preparation, Ouvrir sans 3D opens the attached inspection plan
  directly, cancels the active conversion and stops further STEP conversion.
  A renderer initialization error also opens this fallback. CSV/CAP retain the
  frozen source bytes. Save configuration retains provisional measurements.
  The full machining publication and 3D views are unavailable in fallback mode;
  reopen the saved or original dossier for full preparation.
- Stock/Brut: new default phase and standalone asset views ghost identified
  stock at 25% opacity, while preserving native colors and the existing green
  missing-color fallback. Existing customized views are not overwritten.
- Gamme Config > Outils > Inventaire machine > Diagnostic montage & points de
  coupe: export Workshop-diagnostics.json. The report now records rendered
  station/native mount candidate previews separately from missing transforms.
  No candidate is certified as a physical mounting or collision-safe geometry.
- No changes to native mounting transforms, coordinate-system interpretation,
  native tolerance extraction or SPC mathematics.

Validation:
- 30 JavaScript suites passed, including new failure/cancel path tests,
  stock opacity tests and the existing viewer + inspection integration checks.
- Chromium actual DOM/OOXML publication test passed for both HTML templates:
  exact CAP/CSV bytes, measurement save, printable HTML, inspection sheet in
  the actual XLSX template, archive CRC and XML parsing. Geometry contributors
  stubbed only; not a full 3D browser startup test.
- 38 inspection Python tests passed on the preceding unified patch; the
  calculation and snapshot Python files are unchanged in this patch.
- Full browser navigation blocked by environment policy. Windows/TopSolid
  startup, physical mounting, complete native tolerance recovery and real SPC
  import still require live verification.

For missing cubes / misaligned CS / stickout: send a fresh Workshop-diagnostics
JSON, plus the relevant STEP/dossier or native export evidence if possible.
For missing tolerances: send the new raw Drafting-dimensions.json including
property evidence, not just Controle-cotes.json. No guesses will be substituted
for absent native geometry or tolerance data.
