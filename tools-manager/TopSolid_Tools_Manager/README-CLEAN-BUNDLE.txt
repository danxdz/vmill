TopSolid Tools Manager 9.19.100 — FULL CLEAN / STARTUP FIX

1. Extract the entire ZIP into a new local folder (not inside the ZIP preview).
2. Open TopSolid. Double-click Run-Tools-Manager.cmd at the root.
3. If startup fails, the console stays open and prints the startup log path.
   Optional: TopSolid_Tools_Manager\Check-Startup.cmd checks parsing and Python without connecting to TopSolid.
   Full source tests: TopSolid_Tools_Manager\Run-Source-Check.cmd.
Keep your old installation, saved configurations and Inspection\Corrections.json as backup.
No incremental patches required. Do not copy old program files over this build.

Includes all prior workshop/viewer, CSV/CAP, native drafting, ISO m/f, filters and inspection editor features.
Startup repair: escape the typographic apostrophe in the inspection confirmation string.
New visible launcher checks dependencies and PowerShell syntax, reports startup errors, and preserves logs.
The CAD/Python runtime and SPC engine are unchanged. Older historical release notes remain for reference.

Validation here: 28/28 viewer JS suites; 33/33 drafting Python tests; all PowerShell source files scanned
for typographic quotes and UTF-8 BOM where needed; actual PEIGNE audit produced six 77-field
CAP characteristics after simulated confirmation of ISO m, zero validator errors/warnings.
Windows PowerShell parser, WinForms, live TopSolid and native SPC are not available in this environment.
Use the Windows preflight and test CAP import on an isolated SPC database.
Native tolerance recovery is still incomplete; confirm ISO on original drawings, not merely missing API values.
Additional ISO 286 classes, geometric/angle tolerances, missing turret blocks and alignment remain unverified.
