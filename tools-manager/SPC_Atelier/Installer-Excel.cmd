@echo off
cd /d "%~dp0"
where py >nul 2>nul
if errorlevel 1 (python -m pip install openpyxl) else (py -3 -m pip install openpyxl)
pause
