@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-Drawing-Engine.ps1"
if errorlevel 1 pause
