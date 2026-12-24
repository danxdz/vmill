param([Parameter(Mandatory=$true,Position=0)][string]$Executable,[Parameter(ValueFromRemainingArguments=$true)][string[]]$AppArguments)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$binary=[IO.Path]::GetFullPath($Executable)
$allowed=@((Join-Path $root 'target/debug/vmill-desktop.exe'),(Join-Path $root 'target/release/vmill-desktop.exe'))
if($binary -notin $allowed){
 # Cargo also routes tests and other binaries through its target runner.
 # Forward those normally; never alter their integrity labels.
 $prefix=(Join-Path $root 'target').TrimEnd('\')+'\'
 if(-not $binary.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetExtension($binary) -ine '.exe'){throw 'Cargo executable is outside this project target directory.'}
 & $binary @AppArguments
 exit $LASTEXITCODE
}
# Cargo replaces this file on rebuild. Correct this executable only, before launch.
$result=& (Join-Path $env:SystemRoot 'System32/icacls.exe') $binary /setintegritylevel M 2>&1
if($LASTEXITCODE -ne 0){throw ('Cannot prepare VMill for TopSolid Automation. Start START-VMILL.cmd from Explorer. '+($result -join ' '))}
if($env:VMILL_RUNNER_CHECK_ONLY -eq '1'){Write-Output ('VMILL_RUNNER_READY='+$binary);exit 0}
& $binary @AppArguments
exit $LASTEXITCODE
