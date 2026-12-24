# Read the stored path cursor only. No execute, postprocess, setter or CAM edit.
function ConvertFrom-TsmPointPathRecords {
    param([array]$Records,[string]$DocumentId,[string]$OperationId,[string]$ToolId,[bool]$Complete=$true)
    $state=@{};$points=[ordered]@{}
    foreach($row in $Records){
        foreach($key in $row.Keys){$state[$key]=[string]$row[$key]}
        if([string]$state.MACHINING_NAME -notmatch ('@'+[regex]::Escape($OperationId)+'$')){continue}
        if([string]$state.TOOL_NAME -notmatch ('@'+[regex]::Escape($ToolId)+'$')){continue}
        # Header context belongs to the preceding operation. Require actual motion
        # after both exact native operation and tool identities are established.
        if([string]$state.ITEM_TYPE -notin @('1','2','3','15')){continue}
        if(-not ($row.Contains('ITEM_TYPE') -or $row.Contains('GOTO_XYZ_3D'))){continue}
        $name=[string]$state.OFFSET_NAME
        if($name -notmatch '^(.+)@(\d+)$'){continue}
        $number=$matches[2];$label=$matches[1];$key=$DocumentId+'#'+$number
        if(-not $points.Contains($key)){
            $points[$key]=[pscustomobject]@{key=$key;element_id=$number;label=$label;tool_element_id=$ToolId;source='TopSolid stored toolpath OFFSET_NAME';offset_indices=@();motion_records=0}
        }
        $p=$points[$key];$p.motion_records++
        $index=[string]$state.OFFSET_INDEX
        if($index -and $index -notin $p.offset_indices){$p.offset_indices+=@($index)}
    }
    return [pscustomobject]@{schema='tsm-operation-driven-points/1';document_id=$DocumentId;operation_element_id=$OperationId;tool_element_id=$ToolId;complete=$Complete;points=@($points.Values);errors=@();up_to_date=$null}
}
function Read-TsmOperationDrivenPoints {
    param($Operation,[int]$MaxItems=20000,[double]$MaxSeconds=8)
    $records=New-Object 'System.Collections.Generic.List[object]';$opened=$false;$complete=$false;$errors=@()
    $doc=[string]$Operation.DocumentId.PdmDocumentId;$opId='';$toolId='';$upToDate=$null
    $watch=[Diagnostics.Stopwatch]::StartNew()
    try{
        $ex=[TopSolid.Cam.NC.Kernel.Automating.ElementExId]::new($Operation)
        $nc=$script:CamOperations.GetNCOperation($ex);$tool=$script:CamOperations.GetTool($ex)
        if($nc.IsEmpty -or $tool.IsEmpty){throw 'No native NC operation/tool identity'}
        $opId=[string]$nc.ElementId.Id;$toolId=[string]$tool.Id
        $upToDate=[bool]$script:CamOperations.IsUpToDate($ex)
        $path=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::ToolPath
        $columns=@($path.StartToolPath($Operation));$opened=$true
        if('OFFSET_NAME' -notin $columns -or 'MACHINING_NAME' -notin $columns -or 'TOOL_NAME' -notin $columns){throw 'Native path does not expose point/operation/tool identity columns'}
        for($i=0;$i -lt $MaxItems -and $watch.Elapsed.TotalSeconds -lt $MaxSeconds;$i++){
            $row=$path.NextToolPathItem($Operation)
            if($null -eq $row -or $row.Count -eq 0){$complete=$true;break}
            $item=[ordered]@{}
            foreach($key in @('MACHINING_NAME','TOOL_NAME','OFFSET_NAME','OFFSET_INDEX','ITEM_TYPE','GOTO_XYZ_3D')){
                if($row.ContainsKey($key)){$item[$key]=[string]$row[$key]}
            }
            $records.Add($item)
        }
        if(-not $complete){$errors+=@('Stored path scan limit reached; observed points are partial')}
    }catch{$errors+=@($_.Exception.Message)}finally{if($opened){try{$path.EndToolPath($Operation)}catch{$errors+=@('EndToolPath: '+$_.Exception.Message);$complete=$false}}}
    $result=ConvertFrom-TsmPointPathRecords -Records @($records.ToArray()) -DocumentId $doc -OperationId $opId -ToolId $toolId -Complete $complete
    $result.errors=$errors;$result.up_to_date=$upToDate
    $verified=@()
    foreach($p in $result.points){
        try{
            $id=[TopSolid.Kernel.Automating.ElementId]::new($Operation.DocumentId,[int]$p.element_id)
            if(-not $script:Elements.Exists($id) -or $script:Elements.GetTypeFullName($id) -ne 'TopSolid.Cam.NC.Kernel.DB.Tools.Entities.NCToolDrivenPointEntity'){throw 'Offset ID does not resolve to a native CAM driven point'}
            $key='$TopSolid.Cam.NC.Kernel.DB.Entities.DrivenPointEntity.DrivenPoint'
            if($key -in @($script:Elements.GetProperties($id))){$p.label=[string]$script:Elements.GetPropertyTextValue($id,$key)}
            $verified+=@($p)
        }catch{$result.errors+=@($p.key+': '+$_.Exception.Message);$result.complete=$false}
    }
    $result.points=$verified
    return $result
}
