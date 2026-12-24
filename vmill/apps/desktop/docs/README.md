# VMill Docs — offline 3D machining documentation (v0.14b — free camera + studio rendering)

Polished, operator-focused 3D HTML viewer built from the existing Three.js dependency of **VMill Studio Desktop**. No CDN, tracking, server, or new npm dependency. Generated HTML is self-contained and opens offline by double-clicking.

## Build the included example

From the existing VMill repository:

```powershell
cd apps\desktop
node docs\build.mjs --input docs\examples\op10-demo.json --out "$env:USERPROFILE\Downloads\VMill-OP10-Demo.html"
```

Open `VMill-OP10-Demo.html` in a browser. The demo uses an illustrative horizontal lathe layout with billet seated in chuck and a tool near the front face. It contains fabricated geometry and operations. **Do not use it as a manufacturing instruction.**

## Build your own document

Create a JSON document with schema `vmill-docs-1` (see `examples/op10-demo.json`). Run:

```powershell
node docs\build.mjs --input .\my-operation-doc.json --out .\output\OP10.html
```

`docs/build.mjs` supports a raw VMill **runtime snapshot** with `--input snapshot.json --assets cad-assets.json`, converting node world transforms and tessellated CAD face meshes automatically. A regular `Save project` JSON has schema 7 and contains original STEP sources, **not** world-space snapshots or tessellations. It cannot be fed directly to this converter. The VMill inspector now provides **Advanced settings → 3D documentation → Export 3D scene data**. This creates a `*-docs.json` containing current machine component transforms, cutting-tip points and CAD mesh triangles. It does **not** invent CAM operations. Add validated OP10/OP20 operation metadata to the JSON as shown in the demo before building an operation sheet. The original `Save` function remains unchanged.

## Data fields

- `meta`: title, drawing/reference, revision, author, source, note.
- `parts`: ID/name/category (`machine`, `chuck`, `fixture`, `workpiece`, `holder`, `tool`, `other`), 4×4 **row-major** local-to-world matrix, and geometry. Geometry types: box/cylinder/tool/holder/chuck/fixture with `size` (mm), or `mesh` with CAD face positions/triangle indices.
- `operations`: original execution order, setup (`OP10` etc.), title, tool and tool name, component ID, **actual** point used, diameter, speed, feed and notes. None of these are inferred if omitted.
- `controlPoints`: labelled world-space point XYZ (mm), direction and optional diameter, for 3D markers.
- `axes`: optional current axis positions, for reference only.

## Features and limits

- Unrestricted CAD-style rotation around the clicked point, Alt+drag roll, right/middle/Shift+drag pan, wheel zoom-to-cursor, isometric/front/top views and orientation-preserving Fit. Per-category visibility is collapsed under Layers.
- Operation and setup navigation, search, tool/control-point parameters, PNG capture, printable/PDF layout and CSV operations summary.
- Metal PBR, Three.js RoomEnvironment prefiltered studio reflections, VSM soft shadows and ACES tone mapping. Inspired by PartVeo Drawing Studio Render; uses raster WebGL, not a path tracer. CAD B-Rep normals are preserved when supplied in the asset JSON.
- Printed PDF is static, not embedded interactive 3D. Excel receives CSV/PNG or a link to HTML; no claim of an interactive Three.js viewer inside Excel.
- CAD surfaces are tessellated. Dimensions remain authoritative in CAD/CAM source, not from WebGL pixels. Placeholder meshes are visually illustrative only.
- The current export is a documentation renderer, not a CNC verifier, stock-removal simulation, NC interpreter or collision checker.
- One selected control point per operation is supported. Exports never guess point IDs or diameter values.

## Security and deployment

Static document; no links to external scripts or endpoints. Escape/validate externally supplied data and approve manufacturing values before publication. No Rust files, workspace Cargo manifests, dependencies or deployments are changed. The only existing UI file updated is `App.tsx`, with one new button hidden inside the existing **Advanced settings** disclosure; default Build/Simulate remains untouched.

## Tests

```powershell
node --test docs\tests\docs.test.mjs
```

Use the existing TypeScript/Vite installation for the bundle. This is a separate build, so running normal `npm run tauri dev` remains unchanged.

## Camera reference and QA

Camera interaction was adapted from [`generator-studio/static/freecontrols.js`](https://github.com/danxdz/partveo/blob/feat/drawing-studio-one-app/generator-studio/static/freecontrols.js) in the PartVeo branch; studio materials and environment follow [`render3d.js`](https://github.com/danxdz/partveo/blob/feat/drawing-studio-one-app/generator-studio/static/render3d.js). Original PartVeo source was not modified.

These changes affect the Docs viewer and illustrative sample only, not saved projects, kinematic models, NC or VMill editor. The generated self-contained HTML must be rebuilt from source; an already exported HTML cannot update itself. Confirm local browser WebGL, free orbit over poles and roll, and that real imported STEP parts remain registered to their source assemblies.
