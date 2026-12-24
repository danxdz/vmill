@echo off
cd /d "%~dp0"
where py >nul 2>nul
if errorlevel 1 (
  python SPC_Standalone.py
) else (
  py -3 SPC_Standalone.py
)
if errorlevel 1 pause
