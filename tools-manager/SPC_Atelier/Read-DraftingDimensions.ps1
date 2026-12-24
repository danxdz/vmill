[CmdletBinding()]
param([string]$TopSolidBin,[string]$OutputDirectory,[string]$TopSolidLog,[switch]$ReflectionOnly,[switch]$SelectDrawing,[switch]$DeepScan,[switch]$NativeCatalog,[switch]$SavePdf)
$ErrorActionPreference='Stop'
if(-not $OutputDirectory){$PSBoundParameters['OutputDirectory']=Join-Path $PSScriptRoot ('Drafting-audit-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))}
$shared=Join-Path (Split-Path -Parent $PSScriptRoot) 'DrawingCore/Read-DraftingDimensions.ps1'
& $shared @PSBoundParameters
