$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'Modules\Operation-DrivenPoints.ps1')
function Assert-Point($ok,$message){if(-not $ok){throw $message};Write-Host ('PASS '+$message)}
$capture=Join-Path $PSScriptRoot 'Fixtures\OperationDrivenPoints-live.json'
if(Test-Path $capture){
    $live=Get-Content $capture -Raw -Encoding UTF8|ConvertFrom-Json
    foreach($op in $live.documents[0].operations|Where-Object index -in @(3,7,8)){
        $rows=@(foreach($row in $op.toolpath.items){$r=[ordered]@{};foreach($p in $row.PSObject.Properties){$r[$p.Name]=$p.Value};$r})
        $result=ConvertFrom-TsmPointPathRecords $rows $live.documents[0].document $op.nc_operation.element.id '4053' $op.toolpath.complete
        Assert-Point ($result.complete -and $result.points.Count -eq 1 -and $result.points[0].element_id -eq '4055') ('live OP'+$op.index+' resolves only Point 18, excludes preceding operation context')
    }
}
$rows=@(
    [ordered]@{MACHINING_NAME='Old@99';TOOL_NAME='Tool@5';OFFSET_NAME='Previous@8';ITEM_TYPE='1'},
    [ordered]@{MACHINING_NAME='Current@10';ITEM_TYPE='0'},
    [ordered]@{OFFSET_NAME='Point A@20'},
    [ordered]@{ITEM_TYPE='1'},
    [ordered]@{OFFSET_NAME='Point B@21'},
    [ordered]@{ITEM_TYPE='2'},
    [ordered]@{ITEM_TYPE='2'}
)
$r=ConvertFrom-TsmPointPathRecords $rows 'CAM_REV' '10' '5' $true
Assert-Point ($r.points.Count -eq 2 -and $r.points[0].element_id -eq '20' -and $r.points[1].element_id -eq '21') 'both native points retained without duplication'
Assert-Point ($r.points[1].motion_records -eq 2) 'repeated motion retains usage count'
Assert-Point (-not ($r.points.element_id -contains '8')) 'previous operation point is rejected'
$r=ConvertFrom-TsmPointPathRecords $rows 'CAM_REV' '10' '6' $true
Assert-Point ($r.points.Count -eq 0) 'wrong tool identity cannot assign a point'
$r=ConvertFrom-TsmPointPathRecords @($rows[0],$rows[1],$rows[2]) 'CAM_REV' '10' '5' $true
Assert-Point ($r.points.Count -eq 0) 'headers and offset changes without motion are not used points'
$r=ConvertFrom-TsmPointPathRecords $rows 'CAM_REV' '10' '5' $false
Assert-Point (-not $r.complete -and $r.points.Count -eq 2) 'bounded partial reads preserve observed points and partial status'
Assert-Point (-not ($r.points[0].PSObject.Properties.Name -contains 'd')) 'OFFSET_INDEX is never fabricated as an NC D number'
Write-Host 'Operation driven point tests PASS.'
