Both applications use this single drawing reader and converter.
Keep DrawingCore, SPC_Atelier and TopSolid_Tools_Manager together when moving the portable bundle.
Read-DraftingDimensions.ps1: public API values, typed annotations, automatic native DXF fallback for chamfer notes. PDF is optional, never automatic.
Build-DraftingControl.py: native values first. DXF recovery requires a unique complete table, matching printed markers, and agreement with at least two readable native values. Missing/ambiguous evidence stays unresolved.
Recovered values carry their DXF hash, printed marker and text handles. They do not claim a native annotation-ID link. No tolerances are inferred from recovered text; confirm the plan before inspection limits/CAP export.
Size and angle are separate review rows. Displayed zero angles remain for review. Prefixes are retained.
Existing scripts in both app folders are compatibility entry points. Change shared extraction logic here; retain UI changes in each app.
