TOPSOLID TOOLS MANAGER 9.19.100 - DRAFTING READ-ONLY PROBE (TEST)

This additive experiment does NOT replace the current Manager, templates,
CAD runtime or any previous patch. No TopSolid drawing writes are allowed.
No external installation required; Windows PowerShell and the installed SDK.

1. Extract this ZIP in the existing Tools Manager folder.
2. Run Check-DraftingApi.cmd first. It loads the public Automation DLLs and
   records signatures, versions and hashes. No connection is opened.
3. Open exactly one drawing in TopSolid; finish all native commands.
4. Run Read-DraftingDimensions.cmd. The script checks required signatures
   before connection, refuses active commands, reads table cells and dimension
   candidates and records dirty state before and after the read.
5. Send the resulting Drafting-dimensions.json (even if blocked/partial).

Optional explicit paths (PowerShell from the application folder):
.\Read-DraftingDimensions.ps1 -TopSolidBin 'C:\Program Files\TOPSOLID\TopSolid 7\bin' -OutputDirectory 'C:\path\to\existing\dossier' -TopSolidLog 'C:\path\to\TopSolid.log'

Default output is a new Drafting-audit-<timestamp>-<id> folder. Existing
Drafting-dimensions.json is never overwritten. The optional log comparison
counts appended exceptions; it does not prove which client caused them.
If the log is unavailable, live log verification is pending.

Scope: reflection of public contracts and guarded native getters only.
Unknown native entity classes are recorded and skipped; first unexpected
remote error stops the batch. Split cells are recorded but not interpreted.
Raw secondary data is retained when the reflected output shape is supported.
No guessed tolerance, unit conversion, table-to-dimension marker binding,
page assignment or fit-class limits. These must be checked on the actual API
results before the inspection workbook is created. The six marked dimensions
have not been read or verified yet. This is not a production release.

The main Manager menu, Dossier Controle tab and Excel template integration
are not changed in this diagnostic patch. The next implementation gate is
matching the native table rows and dimension entities, verifying units and
limits, and confirming zero new relevant exceptions and unchanged IsDirty.

No local Windows/TopSolid or PowerShell runtime was available in the authoring
environment: source review and archive integrity only. If the script stops
because of a signature or type mismatch, keep the evidence and do not bypass
its checks.
