TOPSOLID TOOLS MANAGER 9.19.100 - Compact operation / stock appearance patch
2026-12-15 - TEST / Needs verification

BASELINE
Apply over 9.19.100 with the Viewer_Native, Turret_Dimensions and View_Composition patches already installed. No CAD runtime, PowerShell module, source STEP or geometry cache replacement. Back up the two Documentation templates before overwriting.

INSTALL
Close the editor. Extract into the application root, preserving paths. Generate a fresh dossier. For saved configurations, use Modèle par défaut on tool pages and Reprendre les vues outil on operation pages to explicitly reset that page; existing customized pages are not silently replaced. Save the editable HTML to preserve changes. New operation pages copy tool overview geometry, appearance, dimensions and manual composition; camera orientation is reused where asset and view type match. Their layout is compact, and their driven-point details are operation-specific. Existing operation-specific edits are independent. If the operation identity cannot be bound to source geometry, only the native point label is displayed. Native stickout remains a text value unless its anchors are verified.

DEFAULTS
Mounted station and driven-point detail side by side, with a profile when appropriate. Other tools use a profile and cutting-point detail (or isometric when no point is available). Tool and operation thumbnails use the tool's first configured overview. Native colors and ghost focus remain preserved. Stock in the main preparation is ghosted with edges by default. Green reference color is used for neutral CAM stock only when the STEP hierarchy suffix including occurrence identity matches a unique stock reference and rotated dimensions agree within 0.05 mm. Uncolored stock uses documentary green; other source colors are preserved. No geometry or original native appearance is modified. Named stock candidates remain unverified roles. This is documentary styling, not a machining certificate.

VALIDATION
25/25 Node JavaScript suites passed, inline JavaScript syntax checked. Actual P500385 environment STEP was read with OCP; 19 components recovered. Both stock occurrences (cad-5 and cad-17) matched the library stock reference (#008000) while their original STEP colors remain #c0c0c0. Test includes rejection of ambiguous reference matches and independently editable copied operation views. No full GPU/Windows/TopSolid, PDF, Excel or browser end-to-end validation in this turn.

LIMITATIONS
Counter-spindle stock/part is displaced and rotated in the original environment STEP; no verified native placement transform has been established. This patch does not guess a correction. Unresolved pocket identities and unverified dimensions remain unchanged. Previously customized operation views are not automatically overwritten. CAD sections remain subject to the existing single-source CAD backend limitations.
