@echo off
setlocal
cd /d "%~dp0apps\desktop" || (echo Cannot find desktop folder. & pause & exit /b 1)
where node >nul 2>nul || (echo Node.js is required. & pause & exit /b 1)
where npm >nul 2>nul || (echo npm is required. & pause & exit /b 1)
where cargo >nul 2>nul || (echo Rust/Cargo is required for the desktop app. & pause & exit /b 1)
if not exist "node_modules\vite\package.json" (
  echo Installing frontend dependencies in this new project...
  call npm install
  if errorlevel 1 (echo npm install failed. & pause & exit /b 1)
)
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0scripts\prepare-dev.ps1"
if errorlevel 1 (echo Cannot restart VMill safely. See the message above. & pause & exit /b 1)
echo Starting VMill Desktop (Ctrl+C to stop)...
call npm run tauri dev
if errorlevel 1 (
  echo.
  echo Desktop failed. If the error mentions WebView2 0x8000FFFF or 0x800700AA,
  echo run DIAGNOSE-WEBVIEW2.cmd. Reinstalling project source is not a proven fix.
  pause
  exit /b 1
)
endlocal
