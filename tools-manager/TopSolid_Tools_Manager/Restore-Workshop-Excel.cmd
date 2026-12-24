@echo off
powershell.exe -NoProfile -STA -File "%~dp0Restore-Workshop-Excel.ps1" %*
echo Exit code: %ERRORLEVEL%
pause
