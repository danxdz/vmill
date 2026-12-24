TopSolid Tools Manager 9.19.100 - Drafting selection fix (incremental)

Prerequisite: the 9.19.100 Drafting_Control_Main_Patch is already installed.
Extract into the existing TopSolid_Tools_Manager folder containing
TopSolid-Tools-Manager.ps1. Replace the four indicated files. No reinstall.
The Auto ISO templates, main application script, converter and CAD runtime
are not replaced. Back up the four existing files first if desired.

1. Run Run-Source-Check.cmd.
2. Optional targeted offline test from the application folder:
   powershell.exe -NoProfile -File .\Tests\Test-DraftingSelection.ps1
3. Launch Tools Manager and open the Controle cotes tab.
4. Open three drawings in TopSolid, finish any active command, and click
   Lire les cotations du plan. Choose the correct drawing in the popup.
5. Check the plan column, extracted values and Dossier de preuves.
   The JSON selection metadata identifies the chosen native document.
6. Repeat with a single open drawing (no picker), and cancel the picker
   with multiple drawings (no extraction, cancellation evidence only).

Standalone Read-DraftingDimensions.cmd also opens the picker. Direct PS1
invocation requires -SelectDrawing for multiple drawings; without it the
reader fails safely. Exit code 2 means cancelled, not an extraction failure.

No plan is opened, closed, saved, modified or checked out by this patch.
The existing active-command, signature and dirty-state guards remain in place.
The exact native ID, revision and name are checked again after selection.
Selection is explicit; it does not guess the foreground TopSolid document.

Limits: existing six-column native table profile only. The existing
review-required tolerance semantics, CSV and HTML reports are unchanged.
Measurement persistence, Gamme Config integration and native XLSX export
are not part of this fix. Windows PowerShell, WinForms and live TopSolid
verification must be performed on the user's PC; not available in Linux.
