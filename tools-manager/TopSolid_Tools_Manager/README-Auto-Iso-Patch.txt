TOPSOLID TOOLS MANAGER 9.19.100 — Auto ISO and B500 frame fallback (TEST)
Baseline: 9.19.100 CLEAN TEST, including Compact Operations / Stock patch.
Extract into the existing application root; replace the two HTML templates and tests.
No change to the portable CAD runtime, native exporter, original STEP data or drafting reader.
Regenerate a dossier. Existing saved camera settings are not overwritten. Use Modèle par défaut
on individual sheets if you want to apply the new defaults. In a viewer, click ◇ (Iso) to select
and fit the automatic isometric view. In the Vues et orientation menu (▦), use Iso suivante
for alternate angles. Camera changes save as before with the editable HTML. A saved dedicated
Outil · isométrique view is reused by the tool/operation list thumbnail; dimensions, point labels
and mounted-station geometry are excluded from cutting-tool thumbnails.
New default sheets always include an isolated ISO view, alongside profile, detail and station
views where applicable. Operation sheets retain compact inherited layouts and verified points.
Machine view: named native spindle frames determine left/right camera orientation. No placement
is moved or corrected by this camera change. The existing B500 rev2 positioning fallback now
also accepts rev3 where exact station aliases match. Unique frame matches remain documentary
candidates only. Local replay of archived P606455 evidence: 12 single-tool frame matches;
full turret placement/render in the latest export has not been verified. Holder blocks still require
matching environment evidence. Missing/ambiguous native assignments are not invented.
Probable stock branch: green documentary fallback for neutral/absent color, native nonneutral
color preserved, role still unconfirmed. This does not classify the stock as certified.
Validation: 26 JavaScript suites passed, including 32 true ISO camera orientations, six cutting
axis directions, candidate cycling, MS-left projection and clean thumbnail source. GPU rendering,
Windows/TopSolid, and complete publication remain pending. No new live native calls.
