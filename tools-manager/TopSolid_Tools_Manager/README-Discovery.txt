TopSolid Tools Manager - Drafting DLL discovery fix

Replace Read-DraftingDimensions.ps1 in the existing TopSolid_Tools_Manager folder.
No changes to the CAM exporter, native reader module, or portable CAD runtime.
Open TopSolid, finish active commands, run Check-DraftingApi.cmd then Read-DraftingDimensions.cmd.
If discovery fails or multiple installations are detected, run from PowerShell:
  .\Check-DraftingApi.cmd -TopSolidBin "C:\actual\TopSolid\bin"
  .\Read-DraftingDimensions.cmd -TopSolidBin "C:\actual\TopSolid\bin"
Use the actual directory containing both Automation DLLs.
Discovery errors now produce a JSON diagnostic as well.
Static source checks only: Windows PowerShell and live API validation pending.
