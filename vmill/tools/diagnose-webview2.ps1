# Read-only Windows diagnostics. Does not stop services, delete profiles or install anything.
$ErrorActionPreference = 'Continue'
Write-Host '=== WebView2 / VMill diagnostics (read-only) ==='
Write-Host "User: $env:USERNAME | OS: $([Environment]::OSVersion.VersionString)"
Write-Host "WebView2 profile override: $env:WEBVIEW2_USER_DATA_FOLDER"
Write-Host "Browser arguments: $env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS"
Write-Host '--- Relevant processes ---'
Get-CimInstance Win32_Process | Where-Object { $_.Name -in @('vmill-desktop.exe','msedgewebview2.exe') } |
  Select-Object Name, ProcessId, ParentProcessId, ExecutablePath | Format-Table -AutoSize
Write-Host '--- WebView2 runtime paths ---'
$locations = @("${env:ProgramFiles(x86)}\Microsoft\EdgeWebView\Application", "$env:LOCALAPPDATA\Microsoft\EdgeWebView\Application", "$env:ProgramFiles\Microsoft\EdgeWebView\Application")
foreach($p in $locations) { if (Test-Path -LiteralPath $p) { Get-ChildItem -LiteralPath $p -Directory -ErrorAction SilentlyContinue | Select-Object Name,FullName } }
Write-Host '--- Recent VMill/WebView application events ---'
try {
 Get-WinEvent -FilterHashtable @{ LogName='Application'; StartTime=(Get-Date).AddMinutes(-60) } -MaxEvents 150 -ErrorAction Stop |
  Where-Object { $_.Message -match 'vmill|WebView2|msedgewebview2|WebView' } |
  Select-Object -First 8 TimeCreated,ProviderName,Id,LevelDisplayName,@{Name='Summary';Expression={$_.Message.Substring(0,[Math]::Min(500,$_.Message.Length))}} | Format-List
} catch { Write-Host 'Application event log not available:' $_.Exception.Message }
Write-Host 'Diagnostic only: no settings or files changed.'
