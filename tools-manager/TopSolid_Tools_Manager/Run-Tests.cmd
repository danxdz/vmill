@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tests\Run-Tests.ps1"
set "RC=%ERRORLEVEL%"
echo Exit code: %RC%
pause
exit /b %RC%
