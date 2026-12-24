TopSolid Tools Manager 9.19.100 - Controle cotes (TEST)

Extract into the existing TopSolid_Tools_Manager application directory (the folder containing TopSolid-Tools-Manager.ps1).
Keep a backup of the two replaced main scripts. Compatible with the CLEAN_TEST baseline plus the Auto_Iso patch. No HTML viewer templates or CAD runtime files are replaced.
Includes the DLL discovery correction, verified standalone native reader and offline converter.

1. Run Run-Source-Check.cmd first (Windows PowerShell parser).
2. Launch the application as usual. Open the Controle cotes tab.
3. For an offline test, use Ouvrir audit JSON and select the previously generated Drafting-dimensions.json.
4. For a live test, open exactly one drawing in TopSolid and finish active commands. Click Lire les cotations du plan.
5. The grid previews native table entries; use Controle HTML for interactive measurements or CSV / Excel for the CSV report.
6. Dossier de preuves opens the audit directory in the application folder. New output directories are created without overwriting existing evidence. Raw JSON is retained even if conversion fails.

The native read takes place in a separate Windows PowerShell process, using the existing tested reader and installed bin selected by Tools Manager. No CAD setters, save, checkout, creation or undo operations added. The existing active-command and dirty-state guards are preserved.

Limits: six-column native table profile only. An incompatible or incomplete audit is rejected. Numeric deviations from the source table are displayed as review-required, not certified. No invented general tolerances, no guessed marker/entity links. HTML measurements are not persisted. No integrated CAM dossier Controle page or XLSX template sheet yet. Optional standalone log comparison remains available by specifying -TopSolidLog; the GUI does not automatically compare TopSolid.log.

Validation here: actual P606455 JSON replay: 20 markers, 8 explicit intervals, 2 missing nominals; rejected partial, dirty-state-changed and unread-cell audits. Source diff reviewed; ZIP integrity checked. Windows PowerShell parser, WinForms, concurrent connection from manager and live extraction remain to verify on target PC.
