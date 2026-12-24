@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\diagnose-webview2.ps1"
pause
endlocal
