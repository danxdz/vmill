[CmdletBinding(SupportsShouldProcess=$true)]
param()
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')).TrimEnd('\')

function Get-VmillStopTargets($Processes,[string]$RootPath,[int[]]$ExcludedIds){
 $targets=@{}
 $prefix=$RootPath.TrimEnd('\')+'\'
 $binaries=@((Join-Path $RootPath 'target\debug\vmill-desktop.exe'),(Join-Path $RootPath 'target\release\vmill-desktop.exe'))
 foreach($process in $Processes){
  if($process.ProcessId -in $ExcludedIds){continue}
  $exe=[string]$process.ExecutablePath;$command=[string]$process.CommandLine
  $projectExe=$exe.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)
  $projectCommand=$command.IndexOf($prefix,[StringComparison]::OrdinalIgnoreCase) -ge 0
  if($exe -in $binaries -or ($projectExe -and $process.Name -match '^tauri.*\.exe$') -or
    ($process.Name -ieq 'node.exe' -and $projectCommand -and $command -match '(vite|run-frontend\.mjs|tauri)') -or
    ($process.Name -ieq 'powershell.exe' -and $projectCommand -and $command -match 'run-native\.ps1')){
   $targets[[int]$process.ProcessId]=$process
  }
 }
 # Include the old npm/Cargo/Tauri supervisors so they cannot respawn the app.
 # Never climb into terminals or arbitrary applications, and exclude this launch's ancestors.
 $changed=$true
 while($changed){
  $changed=$false
  foreach($child in @($targets.Values)){
   $parent=$Processes | Where-Object { $_.ProcessId -eq $child.ParentProcessId } | Select-Object -First 1
   if($null -eq $parent -or $parent.ProcessId -in $ExcludedIds -or $targets.ContainsKey([int]$parent.ProcessId)){continue}
   if(($parent.Name -ieq 'node.exe' -and $parent.CommandLine -match '(npm-cli\.js|tauri|run-frontend\.mjs)') -or
      ($parent.Name -ieq 'cargo.exe' -and $parent.CommandLine -match '\brun\b') -or $parent.Name -match '^tauri.*\.exe$'){
    $targets[[int]$parent.ProcessId]=$parent;$changed=$true
   }
  }
 }
 return @($targets.Values)
}

$processes=@(Get-CimInstance Win32_Process)
$excluded=@([int]$PID);$current=$PID
while($current){
 $ancestor=$processes | Where-Object { $_.ProcessId -eq $current } | Select-Object -First 1
 if(!$ancestor -or !$ancestor.ParentProcessId -or $ancestor.ParentProcessId -in $excluded){break}
 $current=[int]$ancestor.ParentProcessId;$excluded+=$current
}
$targets=@(Get-VmillStopTargets $processes $root $excluded)
# Stop supervisors first, then the native app and dev server.
$targets=@($targets | Sort-Object @{Expression={if($_.Name -ieq 'vmill-desktop.exe'){1}else{0}}})
foreach($process in $targets){
 if($PSCmdlet.ShouldProcess(('{0} (PID {1})' -f $process.Name,$process.ProcessId),'Stop previous VMill process')){
  $live=Get-Process -Id $process.ProcessId -ErrorAction SilentlyContinue
  if($live){
   # PID reuse must not terminate a different process.
   if($process.CreationDate -and [Math]::Abs(($live.StartTime-$process.CreationDate).TotalSeconds) -gt 1){throw 'Process changed during VMill restart; retry the launcher.'}
   Write-Host ('Stopping previous VMill: {0} (PID {1})' -f $process.Name,$process.ProcessId)
   Stop-Process -InputObject $live -Force
   $live.WaitForExit(5000) | Out-Null
  }
 }
}
if($WhatIfPreference){return}
$deadline=[DateTime]::UtcNow.AddSeconds(5)
do {
 $listeners=@(Get-NetTCPConnection -LocalPort 1420 -State Listen -ErrorAction SilentlyContinue)
 if(!$listeners){break}
 Start-Sleep -Milliseconds 100
} while([DateTime]::UtcNow -lt $deadline)
if($listeners){
 throw ('Port 1420 is occupied by a process outside the stopped VMill session (PID {0}). It was left running.' -f (($listeners.OwningProcess | Select-Object -Unique) -join ', '))
}
