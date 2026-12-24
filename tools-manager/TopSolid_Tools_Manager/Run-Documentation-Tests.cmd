@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Tests\Test-Workshop-Documentation.ps1"
set RC=%ERRORLEVEL%
echo Exit code: %RC%
pause
exit /b %RC%
