# VMill v0.7 — Rust compilation syntax hotfix

Corrected `crates/vmill-machine/src/lib.rs`, sample test fixture:

- `physical_per_program:.5` → `physical_per_program:0.5`

This is the single identified Rust bare floating-point literal in the supplied workspace. No behavior or UI code was changed.

## Verification

- JS tests: 46/46 pass (`node --test web/tests/*.test.mjs`).
- Audited all eight Rust source files for this bare-literal syntax pattern.
- `cargo test --workspace`: **not run in this environment** (Rust toolchain unavailable). Run locally on Windows to confirm the full Rust workspace.

```powershell
cargo test --workspace
cargo run -p vmill-cli
```

The Rust and JavaScript implementations are still separate in v0.7.
