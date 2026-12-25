@echo off
setlocal
set "ROOT=%~dp0"
cd /d "%ROOT%apps\desktop" || exit /b 1
if not exist "node_modules\vite\package.json" (
  echo Installing desktop dependencies...
  call npm install
  if errorlevel 1 exit /b 1
)
echo === Current source tests ===
node tests\builder-v013.cjs "%ROOT%." || exit /b 1
node --test docs\tests\docs.test.mjs || exit /b 1
for %%F in (src\shared\*.test.mjs ..\..\qa\*.test.mjs) do node --test "%%F" || exit /b 1
echo === TypeScript and Vite ===
call npm run build || exit /b 1
echo === Rust targeted tests ===
where cargo >nul 2>nul || (echo cargo not found & exit /b 1)
cd /d "%ROOT%"
cargo test -p vmill-desktop -p vmill-controller -p vmill-stock -p vmill-machine -p vmill-machine-lathe -p vmill-machine-mill || exit /b 1
echo === VERIFY PASS ===
endlocal
