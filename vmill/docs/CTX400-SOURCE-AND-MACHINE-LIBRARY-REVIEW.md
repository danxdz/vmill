# CTX400 source audit and distributable machine candidates

Checked 2026-12-20, read-only. No TopSolid document was edited, saved or reimported. No source geometry has been removed from the importer.

## Native CTX400

`examples/CTX400.TopPkg` exists: 1,861,318 bytes, native TopSolid package header, SHA-256 `2627062f26005186f2a4087265f680def1c0e4dc71c830af4d12af635f7f74d7`. This is not a ZIP or directly loadable VMill/STEP file. Installed IPdm exposes package import/export methods, but no read-only package listing method. The package has not been imported again or independently matched to current PDM contents.

The folder bridge was reconnected to the already-running TopSolid. Live CTX400 is `19_60c59ef6-f11e-4d2b-8a75-599be3b4bd54&2_9_1_16`; its CTX 400e assembly is also present. Six rigid groups and five joints were read. Both currently open CAMs reference that machine. Source dirty flags and CAM dirty flags were unchanged; OP10 was already dirty before the audit.

Native travel: X 152..372 mm (initial 372), Z 122..757 mm (initial 757), Z2 0..855 mm (initial 855). Spindle joint Drehen 2 and turret Pivot 1 are separate rotary joints. Native Pivot 1 permits ±360 degrees; the simplified preset deliberately uses indexed station limits. Do not equate these two conventions or infer radius/diameter programming from geometry.

All eleven native STEP sources are valid OCCT B-Reps. Source document revisions exactly match the live component references. Exact B-Rep bounds were measured without triangulation in definition and machine-document frames. These are envelopes, not recovered nominal design dimensions or OEM specifications. The bounded GetParameters scan exposed no Real parameters in these component documents; this does not establish that no sketch/feature dimensions exist elsewhere.

| Source | Definition envelope, mm |
|---|---|
| CTX 400e assembly | 2085.965 × 1733.010 × 2200 |
| bati | 1500 × 1450 × 2200 |
| main_spindle | 175 × 175 × 100 |
| X | 812.187 × 702.743 × 500 |
| Tailstock Z element | 487 × 528 × 520 |
| 046__54_TAILSTOCK_VM | 487 × 528 × 520 |
| Tourelle | 388 × 425 × 88 |

The native source itself contains overlapping representations at its exported occurrence placements:

- Ground Tailstock Z element versus moving 046__54_TAILSTOCK_VM: common volume 40,576,896.78 mm³, the full moving component volume.
- Ground Tailstock versus moving 046__54_BUSH_BUIL-IN_LI_CENT_VM: common volume 3,252,693.31 mm³, the full moving component volume.
- Ground CTX 400e assembly versus ground bati: partial common volume 10,416,166.28 mm³. This is not enough to call either complete body a duplicate.

Therefore shrinking simplified slides does not resolve source-role ambiguity. Preserve native geometry and identities; review which ground members are static display/reference representations and which moving members are physical collision bodies. Confirm that classification before excluding a body. Do not remove the whole CTX 400e assembly just because it overlaps bati. These checks use the stored native occurrence transforms, not continuous motion or a fresh full STEP export.

Evidence: [dimensions](../qa/ctx400-native-dimensions.json), [live audit](../qa/ctx400-native-live-audit.json).

## Review of the supplied machine-library report

This is a distribution screening, not final legal clearance. Rights must be checked for the exact shipped CAD files and embedded supplier assets; a repository-wide label alone is insufficient. Commercial sale of VMill and reuse of a machine model are separate decisions. Keep each machine package's license, copyright notices, source URL/revision, original engineering sources and change history with that package. Do not assume converting STEP to meshes removes source-license duties.

| Candidate | Verified evidence | Release decision |
|---|---|---|
| User-authored CTX | Authored mechanism, live native graph and exact STEP sources available; underlying component origin not documented by this audit | Best technical first machine; record rights for each included component before public bundling. Native design and simulated controller behavior still need validation. |
| Modulathe | [Repository MIT license](https://github.com/kachurovskiy/modulathe/blob/master/LICENSE) permits distribution/sale with notices | Good turning candidate after checking exact CAD coverage and third-party parts. MIT file speaks of software and documentation; do not treat it as conclusive clearance for every embedded supplier model. |
| OLSK Small CNC | [README](https://github.com/Open-Lab-Starter-Kit/OLSK-Small-CNC/blob/main/README.md) assigns CAD/design/settings CERN-OHL-W v2; media/docs CC BY-SA 4.0 | Good 3-axis candidate with reciprocal source/notice obligations for covered design and modifications. Preserve CAD source and licenses. |
| Mekanika Pro MK2 | [REUSE.toml](https://github.com/mekanika-dev/pro/blob/main/REUSE.toml) explicitly assigns cad/*.step CERN-OHL-S-2.0, documentation/BOM CC BY-SA 4.0 | Real manufactured-machine candidate, with strong reciprocal design-source requirements; evaluate exact adapted package and scope before bundling. STEP uses LFS, files can exceed 100 MB. |
| MyCNC | [Repository](https://github.com/mallemann/mycnc) identifies CERN-OHL-S and CC BY-SA; [CAD notes](https://github.com/mallemann/mycnc/blob/main/cad/README.md) and README exclude third-party vendor models from those grants | Do not bundle the whole assembly on the repository license alone. Replace or separately clear excluded vendor geometry. |
| CARVER X5 | [LICENSE](https://github.com/MakerLabTunisia/CARVER_X5/blob/master/LICENSE.txt) is CC BY-SA 4.0, while [README](https://github.com/MakerLabTunisia/CARVER_X5/blob/master/README.md) says CC BY 4.0; simulation folder exists | Resolve scope/conflict and embedded Mastercam/vendor file rights before bundling. CC BY-SA itself allows commercial use; the issue is the exact applicable grant and files. |
| PrintNC | [Repository license](https://github.com/threedesigns/printNC/blob/master/LICENSE.md) is CC BY 4.0 | Candidate with attribution; this audit has not established that every V4 CAD download from the wiki is covered by this particular repository grant. |
| Innerscene generic VMC | [Asset page](https://www.innerscene.com/tools/library/3d-parts/cnc-vertical-machining-centre-0d0c54eb) explicitly labels original unbranded STEP CC0 and layout/visualization dimensions | Useful generic example; it is not evidence of a real OEM mechanism, travel, controller or verified simulation machine. |
| Haas VF/ST/UMC downloads | [Official download description](https://www.youtube.com/watch?v=PbqsWSmYnFs) establishes availability for layout/fit | Redistribution permission was not established. Keep public bundling pending an applicable grant/permission. Download availability is insufficient evidence. |
| LinuxCNC Vismach | [Upstream simulation sources](https://github.com/LinuxCNC/linuxcnc/tree/master/configs/sim/axis/vismach) | Useful kinematic reference; review per-file licensing before copying code/models. No claim that VMill's 5-axis controller/TCP behavior is validated merely by viewing those examples. |

[CERN OHL authoritative resources](https://cern-ohl.web.cern.ch/) distinguish permissive, weakly reciprocal and strongly reciprocal variants. [CC BY-SA terms](https://creativecommons.org/licenses/by-sa/4.0/) permit commercial adaptation while requiring attribution, change indication and share-alike licensing of adapted material. Neither source supports treating all machine CAD as unrestricted proprietary content.

## Engineering release target

First complete the user's CTX from exact source dimensions and reviewed native rigid-group membership. A distributable machine needs correct component transforms, axis signs/pivots/limits and MCS/WCS, tool/pocket frames, controller dialect and tool-change behavior, plus repeatable home, joint-limit, tool-change, offset and collision tests. Geometry availability alone does not establish NC simulation support. The current controller subset and sampled collision monitor remain limited as documented in RECOVERY.md. Use original STEP/B-Rep as source and cached display/collision meshes; no change to rendering technology is required just to create the library.
