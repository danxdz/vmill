# Developer/Windows test: run from extracted Tools Manager folder.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\Modules\Spreadsheet-Export.ps1')
function Row($n,$v){[pscustomobject]@{SimpleName=$n;Name=$n;FullName=$n;DisplayValue=$v}}
$r=Get-TsmOperationHoleGeometry ([pscustomobject]@{ParameterRows=@((Row 'HoleDiameter' '12 mm'),(Row 'HoleDepth' '25 mm'),(Row 'ToolDiameter' '10 mm'),(Row 'CorrectionDiameter' '5 mm'))})
if($r.DiameterMm -ne 12 -or $r.DepthMm -ne 25){throw 'Explicit feature geometry not preserved'}
$r=Get-TsmOperationHoleGeometry ([pscustomobject]@{ParameterRows=@((Row 'ToolDiameter' '10 mm'),(Row 'HoleDiameter' '0.012'))})
if($null -ne $r.DiameterMm){throw 'Tool diameter or unitless value was inferred'}
$r=Get-TsmOperationHoleGeometry ([pscustomobject]@{ParameterRows=@((Row 'Diamètre du trou' '4,5 mm'),(Row 'HoleDiameter' '5 mm'))})
if($null -ne $r.DiameterMm){throw 'Conflicting hole sizes must remain unresolved'}
Write-Host 'PASS explicit hole dimensions, unit guard and conflict guard'
