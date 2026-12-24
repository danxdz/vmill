@echo off
setlocal
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0run-native.ps1" %*
exit /b %errorlevel%
