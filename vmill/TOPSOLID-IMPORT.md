TopSolid CAM transfer in the existing VMill application
=====================================================

Use **Open TopSolid CAM** with the CAM selected in TopSolid and no active command.
VMill calls `Export-VMillCAM.ps1` in the existing Tools Manager folder. The same
production extractor supplies both applications. No add-in or Python installation
is required; VMill uses the existing portable CAD runtime beside Tools Manager.
`VMILL_TOOLS_MANAGER` and `VMILL_CAD_PYTHON` can explicitly select those folders.

Use **Open** to reopen `imports/TopSolid/VMill-CAM.json`, the validated current
transfer. Save preserves source metadata and current machine axis positions.
Imported tool sources can be inspected with **View tool** without assigning an
unverified physical mount. The TopSolid CAM inspector shows tools, operation
active points, setup evidence and the stored CL trajectory records.

Verified on the active G200 CAM, 19 December 2026:

- 11 native rigid groups, 10 joints, 9 movable axes.
- 15 unique machine source STEP documents, 16 machine geometry occurrences.
- Full package: 24 source assets, 25 attached/library geometry instances.
- Four tools and four operations; every operation has one native active point.
- 392 stored CL records across four operations, all cursor scans complete.
- Original CAM dirty state remained false throughout export.
- Exact metadata and CL records survive VMill save/reopen.
- Reopening the complete cached test package took about 2.6 seconds in the
  integration test. First conversion and native extraction take longer.

The CL API returns sparse native records: carry-forward context, native axis IDs,
tool and holder IDs, origins, interpolation/feed settings and active-point IDs.
Its standard units are metres, radians, metres/second and revolutions/minute.
For this CAM, `GOTO_XYZ_3D` and `TOOL_V3D` strings are empty; native machine-axis
values are available. These records are preserved directly, not presented as a
generated APT program.

Remaining work before motion playback:

- Bind native CAM axis entities to source mechanism joints. Descriptions such as
  X1 are evidence to review; name matching alone is not used as a binding.
- Resolve two tool-source assemblies with multiple CAM inclusions and attach
  each actual tool/holder instance to its correct carrier/pocket.
- Verify initial poses, driven-point frames and work offsets against TopSolid.
- Implement and validate channel/synchronisation and controller interpretation.

Posted NC is a separate input. This CAM currently selects the generic VirtualNC
postprocessor and has no stored posted NC. Automatic postprocessing was not run:
an isolated output destination and the intended controller still need validation.
The recent TopSolid log and saved postprocessor configuration did not establish a
different last-used production post. CL inspection does not certify posted NC,
material removal or collision checking.

Validation: Tools Manager 156 regression tests passed; VMill 30 desktop tests
passed; live machine and complete CAM import/round-trip tests passed; frontend
production build passed. Interactive application rendering has not been inspected
in this change. Existing warnings: unused Rust `arr` function and large Vite chunk.


Viewport rendering and camera
-----------------------------

VMill uses Three.js through React Three Fiber. The bundled STEP renderer is the
same PartVeo OCCT/XCAF code as the newer Tools Manager documentation renderer.
It preserves native colors, occurrence placements and analytic CAD normals.
The viewport uses a studio environment, physical matte materials and ACES tone
mapping. Existing face, edge and vertex selection remains available.

Drag to rotate freely with trackball controls, right-drag to pan and wheel to
zoom. The Up selector affects the camera only: Auto uses Y-up for the current
native CAM import and Z-up for preset machines. Choose X/Y/Z explicitly for other
source conventions. Machine coordinates, axis directions and joints are not
rotated. Fit frames all visible machine geometry, or the isolated component.
Hidden unmounted CAM sources are excluded from whole-machine framing.

The render cache is versioned by STEP, provider code and the bundled mesher.
Reopen a saved CAM/project to regenerate older meshes. The G200 first conversion
with the upgraded renderer took about 75 seconds in the integration test;
subsequent opens use cached geometry. No fresh TopSolid extraction is required.

Render validation: production frontend build, three camera/visibility tests,
30 desktop tests, the complete G200 import/save/reopen test, and the shared CAD
renderer color/normal/occurrence regression checks passed. The native G200
viewport and free-orbit behavior still require interactive confirmation.

Clipping and technical render correction, 19 December 2026
--------------------------------------------------------

Near/far planes now update on every camera move instead of retaining the large
near plane calculated at Fit. A logarithmic depth buffer keeps precision for
both whole-machine and close tool views. Zoom regression tests cover close,
inside-assembly and distant views at several model scales.

Native feature-edge outlines from the shared PartVeo mesher are displayed with
depth testing; triangle edges, periodic seams and tangent joins are excluded.
The technical material preset preserves native colors. Key and fill lights now
follow the view and model scale, targeting the actual assembly center.

Validated: frontend production build, five camera/visibility tests, 30 desktop
tests, and the complete G200 import/save/reopen test. The changed outline payload
requires one render-cache rebuild when opening an existing saved package; a new
TopSolid export is unnecessary. The native G200 viewport still needs visual
confirmation; only the preset machine was visible during the app inspection.

Rendering modes and kinematics controls
--------------------------------------

The viewport now exposes the same Technical, Matte, Studio and Polished finish
values as Tools Manager PartVeo. Studio is the initial default. Edges toggle CAD
outlines independently of face/edge selection. Lighting exposes exposure from
0.3 to 2.0. Finish, edges and exposure are remembered in local viewport settings;
changing them does not reconvert STEP or reset the camera.

Kinematics opens the axis panel with current Rust axis values, configured limits,
linear/rotary jog steps, home controls and optional joint-axis markers. Clicking
an axis name selects its driven node. Preset turret T uses station indexing;
native mechanism axes use their existing imported joint graph. Geometry locks
continue to protect assembly edits and do not disable joint jogging. Native NC
axis/channel binding and motion playback remain unverified and blocked.

B-Rep architecture: Rust owns kinematics and original STEP/project sources. The
portable OpenCascade provider reads B-Rep and supplies display triangles, analytic
surface normals, native colors, true CAD outline segments and selection metadata.
Three.js renders that display snapshot. There is no Rust B-Rep kernel integrated
in this desktop path, and the renderer is not a CAD modeling kernel.

Validation: frontend production build passed, five camera/visibility tests passed,
and 18 Rust machine/kinematics tests passed. The updated controls and imported
G200 colors were observed in the running app. Interactive toggle testing was
stopped when the computer-use tool detected user input.