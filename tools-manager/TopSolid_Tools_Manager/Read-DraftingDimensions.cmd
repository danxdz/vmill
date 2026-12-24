@echo off
setlocal
powershell.exe -NoProfile -STA -File "%~dp0Read-DraftingDimensions.ps1" -SelectDrawing %*
set "RC=%ERRORLEVEL%"
echo Exit code: %RC%
pause
exit /b %RC%
