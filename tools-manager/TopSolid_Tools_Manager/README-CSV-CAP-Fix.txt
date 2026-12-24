TopSolid Tools Manager 9.19.100 - CSV / CAP corrective patch

Close Tools Manager. Extract these files directly over the existing application root, preserving Modules and Tests. Requires previous Workshop Control and Native Dimensions patches. No CAD runtime, viewer or existing SPC GUI replacement.

1. Run Run-Source-Check.cmd, then restart Tools Manager.
2. Contrôle cotes > Importer CSV / audit... > select the original CSV exported by TopSolid (Repère;Valeur;Tolérance;Commentaire;Page;Zone).
3. CSV toutes les cotes or CSV sélection. For CAP, select only rows with explicit limits in mm, enter the actual PN, review source drawing and revision and confirm. Native SPC import must first be tested on an isolated database.

CSV has no actual PDM revision or PN. Its SHA256 is a source fingerprint only; verify the original drawing. No inferred general tolerance, no rounding correction, no inferred nominal for empty entries. The original source file is copied into the evidence directory. CSV works without the SPC engine. CAP loads SPC_Cap_Engine.py by absolute path, without Tkinter or sys.path changes. Existing V10.3 calculations and CAP structure are unchanged.

Native reading: added reflected IDraftings.GetDraftingDimensions(ElementId) alongside the existing view inventory, plus an inventory of excluded dimension/annotation types when scanning elements. Live behavior is unverified. If still incomplete, send the NEW raw Drafting-dimensions.json (Dossier de preuves), not only Controle-cotes.json. The CSV import is a reliable alternative for the supplied CSV format, not a proof of complete live extraction.

Offline validation: 8 export + 6 native fallback + 5 CSV/import/isolated-runtime tests passed; the supplied CSV independently produced 19 rows, 8 explicit intervals, 2 missing nominals; a CAP with the 8 eligible rows under a fictitious PN had 77 fields per row and zero validator errors/warnings. No native SPC/TopSolid or WinForms execution in the test environment.
Tests: python Tests/Test-DraftingSelectionExport.py; python Tests/Test-DraftingNativeFallback.py; python Tests/Test-DraftingCsvImport.py
