@echo off
setlocal
set "CHECKER=%~dp0Test-Source.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$t=$null;$e=$null;[void][System.Management.Automation.Language.Parser]::ParseFile($env:CHECKER,[ref]$t,[ref]$e); if($e.Count -gt 0){Write-Host ('FAIL - Test-Source.ps1 has ' + $e.Count + ' parser error(s).') -ForegroundColor Red; foreach($x in $e){Write-Host ($x.Extent.StartLineNumber.ToString()+':'+$x.Extent.StartColumnNumber.ToString()+' '+$x.Message) -ForegroundColor Red; Write-Host $x.Extent.Text}; exit 90} else {Write-Host 'PASS - Test-Source.ps1 parser check.' -ForegroundColor Green}"
if errorlevel 1 exit /b %errorlevel%
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%CHECKER%"
exit /b %errorlevel%
