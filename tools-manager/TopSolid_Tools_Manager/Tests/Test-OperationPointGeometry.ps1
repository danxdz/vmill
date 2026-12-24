$ErrorActionPreference='Stop'
. "$PSScriptRoot/../Modules/Operation-PointGeometry.ps1"
$live=Get-Content "$PSScriptRoot/Fixtures/OperationPointGeometry-live.json" -Raw|ConvertFrom-Json
$checks=0
function Check($condition,$name){if(-not $condition){throw $name};$script:checks++}
foreach($op in $live.operations){
 $p=$op.native_point_usage.points[0];$g=$p.geometry
 $candidate=[pscustomobject]@{asset=$g.asset;tool_key=$g.tool_key;source_document_id=$g.source_document_id;source_point_key=$g.source_point_key;source_xyz_mm=$g.source_xyz_mm;cam_occurrence_key=$g.cam_occurrence_key;cam_xyz_mm=$g.cam_xyz_mm;transform=$g.transform}
 $args=@{Point=$p;Candidates=@($candidate);Asset=$op.asset;ToolKey=$g.tool_key;Revision=$live.cam_document_id}
 Check ($null -ne (Resolve-TsmDrivenPointSource @args)) ('Native OP'+$op.index)
 $args.Candidates=@($candidate,$candidate);Check ($null -eq (Resolve-TsmDrivenPointSource @args)) 'Ambiguous candidates rejected'
 $args.Candidates=@($candidate);$args.Asset='foreign';Check ($null -eq (Resolve-TsmDrivenPointSource @args)) 'Foreign asset rejected'
 $args.Asset=$op.asset;$old=$p.compensation_mm[0];$p.compensation_mm[0]+=1;Check ($null -eq (Resolve-TsmDrivenPointSource @args)) 'Compensation discrepancy rejected';$p.compensation_mm[0]=$old
}
Check (-not (Test-TsmPointRigidMatrix @(2,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1))) 'Scaled frame rejected'
$ctx=Get-Content "$PSScriptRoot/Fixtures/OperationPointGeometry-CTX.json" -Raw|ConvertFrom-Json
foreach($op in $ctx.operations){
 $p=$op.native_point_usage.points[0]
 $toolKey=$ctx.cam_document_id+'#'+$p.tool_element_id
 $binding=Resolve-TsmDrivenPointSource -Point $p -Candidates $ctx.candidates -Asset $op.asset -ToolKey $toolKey -Revision $ctx.cam_document_id
 Check ($null -ne $binding) ('CTX native OP'+$op.index)
 Check ($binding.compensation_frame -in @('occurrence_axes','cam_or_equivalent_occurrence_axes')) 'CTX compensation frame recorded'
 $bad=$p.compensation_mm[0];$p.compensation_mm[0]+=1
 Check ($null -eq (Resolve-TsmDrivenPointSource -Point $p -Candidates $ctx.candidates -Asset $op.asset -ToolKey $toolKey -Revision $ctx.cam_document_id)) 'CTX incorrect compensation rejected'
 $p.compensation_mm[0]=$bad
 $candidate=@($ctx.candidates|Where-Object {$_.tool_key -ceq $toolKey})[0]
 $old=$candidate.transform[3];$candidate.transform[3]+=1
 Check ($null -eq (Resolve-TsmDrivenPointSource -Point $p -Candidates $ctx.candidates -Asset $op.asset -ToolKey $toolKey -Revision $ctx.cam_document_id)) 'CTX incorrect projection rejected'
 $candidate.transform[3]=$old
}
Write-Host "PASS $checks point geometry assertions"
