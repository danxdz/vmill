TopSolid Tools Manager v9.19.19 - Excel report templates (TEST)
============================================================

Select a CAM document in the CAM Operations list. Use "Export selected Excel
report" and choose a workbook from the Excel dropdown. The Save As dialog
saves ONE report for that CAM; the original template is never overwritten.

- Standard Excel: original full technical workbook, including raw parameters.
- TopSolid_Modele_Atelier_Pro_v5_1.xlsx: compact workshop report, restored dark
  header, fixed-height tool picture rows, combined milling/turning geometry,
  and an uncluttered operations sheet. Diameters derived only from a verified
  same-CAM operation link are labeled "Ø CAM".

- TopSolid_Modele_Atelier_Essentiel_v4.xlsx: concise 2-sheet workshop report;
  only operation-linked tools (80 tool, 180 operation slots).
- TopSolid_Modele_Atelier_Clair_v3.xlsx: previous detailed workshop layout.
- TopSolid_Modele_Outils_Detail_v2.xlsx: previous technical tool layout.
- TopSolid-Excel-Template-v9_18_1.xlsx: reference workbook, not a template.

The dropdown scans actual .xlsx files in this directory. Click Refresh after
adding a file. A compatible template must contain {{tool.*}} or
{{operation.*}} placeholders in worksheet cells. Unsupported files are listed
as unavailable; placeholders must have enough prepared rows for the CAM.

Only tools explicitly linked from selected CAM operations appear in the new
report. The app MUST NOT substitute machine-mounted inventory or another CAM's
tools. If TopSolid exposes no verified tool link, the value remains empty.
Review machining data against TopSolid before releasing a workshop report.

Atelier Pro v5.1 has 80 tool slots and 180 operation slots. It does not list
all operation descriptions inside a tool row: use the Operations sheet, or
Standard Excel for full raw TopSolid parameters. Missing values stay blank
or as a dash; supplier data is not inferred.
