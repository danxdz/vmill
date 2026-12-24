@echo off
call "%~dp0Run-TopSolid-Tools-Manager.cmd" -CheckOnly
if errorlevel 1 exit /b %errorlevel%
pause
exit /b 0
