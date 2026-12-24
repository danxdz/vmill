TOPSOLID TOOLS MANAGER 9.19.100 - DOSSIER + GAMME DE CONTROLE

Base: FULL_CLEAN_STARTUP_FIX + Simple_Auto_ISO. This patch includes the
Simple_Auto_ISO changes, so either baseline is supported. Close Tools Manager,
extract over the application folder (the folder containing Modules and
Documentation), run Check-Startup.cmd, then launch normally.

1. Contrôle cotes: read/import the correct plan, check the automatic m/f
   proposals and manual corrections. Choose all dimensions or selection.
2. Select the corresponding CAM and use the existing workshop dossier export.
   When a plan is loaded, enter its PN (blank = export without inspection).
   Review CAM/plan identity, revision, nominal values, limits and CAP exclusions.
3. Gamme-Config.html / Dossier.html now have a Contrôle cotes tab.
   The snapshot retains all requested rows, including unresolved ones.
   The CAP contains eligible reviewed characteristics only. It is generated
   by the existing Python engine; the browser downloads the frozen bytes.
4. CSV and CAP are available in the dossier's Inspection subdirectory and
   in the new tab. If none are eligible, there is no CAP. Inspection-plan.json
   records source hash, revision, row identities, and CAM identity.
5. Three draft measurement inputs per row. Enregistrer configuration saves
   these in a new prepared HTML. No automatic conformity decision. The
   printable publication and Gamme-Atelier.xlsx include the inspection table
   and draft measurements. CSV/CAP retain the frozen characteristic definitions.
   To change dimensions, use Tools Manager and generate a new snapshot.

Verification in this environment:
- 34 existing drafting Python tests, 4 new snapshot tests, 28 existing JS suites,
  and new targeted JS inspection UI test (both templates) passed.
- Real PEIGNE audit: 6 rows / 6 CAP after simulated ISO f confirmation;
  previous CSV: 19 rows / 13 CAP after simulated ISO m confirmation;
  both 0 CAP validator errors/warnings. No real SPC import performed.
- JS syntax checks passed; no typographic quotes in modified PowerShell.
- Full browser smoke attempt: file:// blocked by environment; set_content
  attempt timed out. Windows PowerShell parser, real Windows UI, full browser
  XLSX/HTML publication and live TopSolid/SPC import remain unverified.
- Geometry and native tolerancing unchanged. No invented mounting geometry,
  no automatic drawing/CAM or operation association, no CAD database writes.
