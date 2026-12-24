@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Export-NativeToolMetadata.ps1"
echo Exit code: %ERRORLEVEL%
pause
