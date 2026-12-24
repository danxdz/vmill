@echo off
setlocal
set "ROOT=%~dp0"
cd /d "%ROOT%apps\desktop" || (echo Cannot find desktop folder. & pause & exit /b 1)
where node >nul 2>nul || (echo Node.js is required. & pause & exit /b 1)
if not exist "node_modules\vite\package.json" (
  echo Installing frontend dependencies in this new project...
  call npm install
  if errorlevel 1 (echo npm install failed. & pause & exit /b 1)
)
echo Building complete OFFLINE interactive 3D document...
node docs\build.mjs --input docs\examples\op10-demo.json --out "%ROOT%VMill-Docs-Demo.html"
if errorlevel 1 (echo 3D documentation build failed. & pause & exit /b 1)
start "" "%ROOT%VMill-Docs-Demo.html"
endlocal
