@echo off
setlocal
if "%~1"=="" (
  echo Glissez Drafting-dimensions.json sur ce fichier CMD.
  pause
  exit /b 2
)
set "PY=%~dp0CadBackend\runtime\python.exe"
if not exist "%PY%" (
  echo Runtime CAD portable introuvable. Extraire dans le dossier Tools Manager.
  pause
  exit /b 2
)
"%PY%" "%~dp0Build-DraftingControl.py" "%~f1"
set "RC=%ERRORLEVEL%"
echo Exit code: %RC%
pause
exit /b %RC%
