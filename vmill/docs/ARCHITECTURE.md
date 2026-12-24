# VMill v0.6 architecture — replaceable modules, not independent copies of the app

```
                  Web host (JavaScript demo, v0.6)
                     | module registry v1
           machine / nc / display geometry modules
                     |
             planned Tauri/IPC adapter       <-- not implemented yet
                     |
                       Rust workspace
                       vmill-core
                    /     |       \
        vmill-machine  vmill-nc  vmill-geometry-api
                |                        |
        machine-lathe               geometry-obj
                \____ vmill-plugin-api ____/
```

## Non-negotiable boundaries

1. **World transforms:** `vmill-core` owns mm-based vectors, rotations and parent-child poses. Providers do not invent a second machine coordinate system.
2. **Machine joints:** `vmill-machine` owns linear/rotary motion and travel limits; CNC X may be diameter-coded (0.5 physical scale). Turret T indexing is independent from X/Z. The lathe preset is a plugin crate, not a special case inside the core.
3. **NC interpreter:** a controller-independent motion result, with explicit unsupported G/T/M codes. `vmill-nc` v0.6 accepts G0/G1 X/Z plus basic modes only. It is *not* production FANUC or Siemens support.
4. **Geometry:** `vmill-geometry-api` owns an abstract provider trait. Triangle meshes are for display and mesh selection; analytic faces and intersections can only be answered by a B-rep implementation. The OBJ plugin intentionally rejects STEP and B-rep capabilities. Stored projects must reference original source geometry; in-memory provider handles are not serializable stable file IDs.
5. **Modules:** `vmill-plugin-api` uses an explicit static registry and versioned metadata. Rust dylibs lack a stable shared ABI. Future external plugins should use a versioned C ABI, Wasm Component Model, or out-of-process RPC (with permission and resource boundaries), not arbitrary dynamically loaded Rust traits.
6. **Safety:** geometry load ≠ machinable solid; path preview ≠ verified NC; simulation ≠ proof of machine clearance. Unsupported operations fail closed.

## Browser bridge status

The browser UI is running **JavaScript adapters** under `web/modules/` and preserves v0.5.2 motion and WebGL2 viewer. It is **not yet executing the new Rust crates**. The Rust CLI demonstrates the separate native modular API when compiled on a Rust-enabled computer. V0.7 should add Tauri commands that expose Rust machine poses/NC segments to Three.js or the existing viewer, then remove the corresponding JS authority.

## Future geometry providers

- `geometry-occt`: native OCCT-backed STEP import and analytic B-rep queries.
- `geometry-solidcore`: experimental native Rust STEP/B-rep provider.
- `geometry-obj`: current fully included mesh-only provider (display, no analytic geometry).

The application never selects face indices as durable IDs. Use geometry-provider references with explicit invalidation and source-hash/revision tracking.
