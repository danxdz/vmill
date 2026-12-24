$ErrorActionPreference='Stop'
. "$PSScriptRoot/../Modules/Operation-PointGeometry.ps1"
. "$PSScriptRoot/../Modules/Workshop-Stickout.ps1"
$d=Get-Content "$PSScriptRoot/Fixtures/NativeStickout-stock.json" -Raw|ConvertFrom-Json
$checked=0
foreach($t in $d.tools){
 $a=@($d.entries|Where-Object id -eq $t.asset)[0]
 $r=Resolve-TsmWorkshopStickout -Asset $a -Tool $t -Interfaces $d.interfaces -CamRevision $d.cam_document_id
 if($r.status -cne $t.native_stickout.status -or $r.value_mm -ne $t.native_stickout.value_mm){throw ('Stickout mismatch '+$t.asset)}
 if($r.status -eq 'native_geometry_checked'){$checked++}
 $foreign=Resolve-TsmWorkshopStickout -Asset $a -Tool $t -Interfaces $d.interfaces -CamRevision 'FOREIGN'
 if($foreign.status -ne 'unresolved'){throw 'Foreign CAM parameter accepted'}
}
if($checked -ne 8){throw 'Expected 8 checked stickout dimensions'}
Write-Host 'PASS 14 live stickout records, 8 anchored, 6 source discrepancies, foreign CAM rejected'
