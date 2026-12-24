@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tests\Test-Excel-Templates.ps1"
if errorlevel 1 pause
exit /b %errorlevel%
