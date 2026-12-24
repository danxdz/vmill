$ErrorActionPreference = 'Stop'
Write-Host '=== Rust machine / NC / geometry workspace ==='
cargo test --workspace
if ($LASTEXITCODE -ne 0) { throw 'Rust tests failed' }
Write-Host '=== Browser runtime registry / lathe tests ==='
Push-Location "$PSScriptRoot/web"
try {
  node --test tests/*.test.mjs
  if ($LASTEXITCODE -ne 0) { throw 'Browser tests failed' }
} finally { Pop-Location }
