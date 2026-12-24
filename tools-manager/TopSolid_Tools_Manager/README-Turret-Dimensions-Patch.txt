TopSolid Tools Manager 9.19.100 — incremental turret/dimension patch

BASE: Claude's 9.19.100 archive plus Viewer_Native_Patch (previous patch).
Extract over that application's root, preserving paths. Back up the five files first. No runtime, original STEP, configuration or generated cache is overwritten by this ZIP. Generate a fresh dossier. For pages already customized, use Modèle par défaut only if you want to reset them. Save editable HTML to preserve camera and annotation settings.

Changes: original Vericut STEP metadata retained; only a temporary XCAF rendering copy is sanitized. Native fixture assembly grouping, explicit holder names, B500-specific documentary turret reconstruction for two observed machine revisions, separate inventory turret view, camera orientation reuse on new operation views, explicit axis measurements and native dimension margin. Nonmatching stickout pairs are skipped rather than aborting the whole capture.

Verified offline against P500385_300 fresh dossier: 19 environment components, 3 blocks, 5 station-tool associations, 16/16 turret occurrence candidates, two fixture groups (8 and 3 parts), 3 newly composable native stickout assemblies from 7 captured candidates. 22 existing JS suites and the new dimension test passed.

Limitations: candidate positions are documentary, not collision-certified; exact P1/P2 focus remains unverified. No new CAM point binding or phase-result stock extraction. Stock role remains a candidate when native identity is missing. Other CAD composition errors can still abort a batch. No live TopSolid, browser GPU, full PDF/Excel or Windows runtime verification. Original source STEP remains authoritative. This is a TEST patch.
