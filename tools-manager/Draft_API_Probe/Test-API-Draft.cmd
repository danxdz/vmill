@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tests\Check-Startup.ps1"
if errorlevel 1 goto failed
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tests\Test-NativeReflection.ps1"
if errorlevel 1 goto failed
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Tests\Test-TableCsv.ps1"
if errorlevel 1 goto failed
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Test-DraftAPI.ps1" -SelectDrawing -TryCsvExporter
set "RC=%ERRORLEVEL%"
echo.
echo Code retour : %RC%
echo Envoyer le dossier de diagnostic indique par Evidence.
pause
exit /b %RC%
:failed
echo Test local echoue. Aucune connexion ouverte.
pause
exit /b 1
