# Read-only point geometry correspondence. Coordinates never match by label or list order.
function Test-TsmPointNumbers {
    param([array]$Values)
    foreach($v in $Values){$n=0.0;if(-not [double]::TryParse([string]$v,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n) -or [double]::IsNaN($n) -or [double]::IsInfinity($n)){return $false}}
    return $true
}
function Test-TsmPointRigidMatrix {
    param([array]$Matrix)
    if($Matrix.Count -ne 16 -or -not (Test-TsmPointNumbers $Matrix)){return $false}
    for($i=0;$i -lt 4;$i++){if([math]::Abs($Matrix[12+$i]-@(0,0,0,1)[$i]) -gt 1e-8){return $false}}
    for($i=0;$i -lt 3;$i++){for($j=0;$j -lt 3;$j++){$dot=0.0;for($k=0;$k -lt 3;$k++){$dot+=$Matrix[4*$i+$k]*$Matrix[4*$j+$k]};$expected=0;if($i -eq $j){$expected=1};if([math]::Abs($dot-$expected) -gt 1e-5){return $false}}}
    $det=$Matrix[0]*($Matrix[5]*$Matrix[10]-$Matrix[6]*$Matrix[9])-$Matrix[1]*($Matrix[4]*$Matrix[10]-$Matrix[6]*$Matrix[8])+$Matrix[2]*($Matrix[4]*$Matrix[9]-$Matrix[5]*$Matrix[8])
    return ([math]::Abs($det-1) -lt 1e-5)
}
function Read-TsmDrivenPointCompensation {
    param($Element)
    $keys=@($script:Elements.GetProperties($Element));$values=@()
    foreach($axis in @('X','Y','Z')){
        $key='$TopSolid.Cam.NC.Kernel.DB.Entities.DrivenPointEntity.DrivenPointCompensation'+$axis
        if($keys -notcontains $key -or [string]$script:Elements.GetPropertyType($Element,$key) -ne 'Real'){return $null}
        $value=[double]$script:Elements.GetPropertyRealValue($Element,$key)
        if([double]::IsNaN($value) -or [double]::IsInfinity($value)){return $null}
        $values+=@($value*1000)
    }
    return ,$values
}
function Resolve-TsmDrivenPointSource {
    param($Point,[array]$Candidates,[string]$Asset,[string]$ToolKey,[string]$Revision)
    $xyz=@($Point.compensation_mm)
    if($xyz.Count -ne 3 -or -not (Test-TsmPointNumbers $xyz) -or -not $Point.key -or -not $Point.key.StartsWith($Revision+'#',[StringComparison]::Ordinal) -or $ToolKey -cne ($Revision+'#'+$Point.tool_element_id)){return $null}
    $pointMatches=@(foreach($c in $Candidates){
        if($c.asset -cne $Asset -or $c.tool_key -cne $ToolKey -or @($c.cam_xyz_mm).Count -ne 3 -or @($c.source_xyz_mm).Count -ne 3 -or @($c.transform).Count -ne 16){continue}
        if(-not (Test-TsmPointNumbers (@($c.cam_xyz_mm)+@($c.source_xyz_mm))) -or -not (Test-TsmPointRigidMatrix $c.transform) -or -not $c.source_point_key.StartsWith($c.source_document_id+'#',[StringComparison]::Ordinal) -or -not $c.cam_occurrence_key.StartsWith($Revision+'#',[StringComparison]::Ordinal)){continue}
        $projectionGood=$true;$camCompGood=$true;$occurrenceCompGood=$true
        for($i=0;$i -lt 3;$i++){
            $projected=$c.transform[4*$i]*$c.source_xyz_mm[0]+$c.transform[4*$i+1]*$c.source_xyz_mm[1]+$c.transform[4*$i+2]*$c.source_xyz_mm[2]+$c.transform[4*$i+3]
            # Compensation is a vector: rotate it, never apply occurrence translation.
            $rotatedNegative=-($c.transform[4*$i]*$xyz[0]+$c.transform[4*$i+1]*$xyz[1]+$c.transform[4*$i+2]*$xyz[2])
            if([math]::Abs($projected-$c.cam_xyz_mm[$i]) -gt 0.001){$projectionGood=$false}
            if([math]::Abs($xyz[$i]+$c.cam_xyz_mm[$i]) -gt 0.001){$camCompGood=$false}
            if([math]::Abs($rotatedNegative-$c.cam_xyz_mm[$i]) -gt 0.001){$occurrenceCompGood=$false}
        }
        if($projectionGood -and ($camCompGood -or $occurrenceCompGood)){
            $frame=if($camCompGood -and $occurrenceCompGood){'cam_or_equivalent_occurrence_axes'}elseif($occurrenceCompGood){'occurrence_axes'}else{'cam_axes'}
            [pscustomobject]@{candidate=$c;compensation_frame=$frame}
        }
    })
    if($pointMatches.Count -ne 1){return $null}
    $match=$pointMatches[0];$c=$match.candidate
    return [pscustomobject]@{schema='tsm-driven-point-geometry/1';status='native_geometry_checked';cam_document_id=$Revision;point_key=$Point.key;tool_key=$ToolKey;asset=$Asset;source_document_id=$c.source_document_id;source_point_key=$c.source_point_key;source_xyz_mm=$c.source_xyz_mm;cam_occurrence_key=$c.cam_occurrence_key;cam_xyz_mm=$c.cam_xyz_mm;compensation_mm=$xyz;compensation_frame=$match.compensation_frame;transform=$c.transform;units='mm';tolerance_mm=0.001;method='Exact source publication identity; rigid source-to-CAM projection; negative compensation agrees with native CAM point in the recorded frame'}
}
function Get-TsmOperationPointGeometry {
    param($Document,[array]$Assets,[array]$Operations,$MountEvidence)
    $revision=Get-TsmWorkshopRevision $Document
    $result=[ordered]@{schema='tsm-operation-point-geometry/1';cam_document_id=$revision;candidates=@();bound=0;unresolved=0;errors=@()}
    if($MountEvidence.cam_document_id -cne $revision){$result.errors+=@('Mounting evidence revision mismatch');return [pscustomobject]$result}
    $geo=[TopSolid.Kernel.Automating.TopSolidHost]::Geometries3D
    $entities=[TopSolid.Kernel.Automating.TopSolidHost]::Entities
    $nativeOccurrences=@($MountEvidence.occurrences);$seen=@{}
    foreach($o in $nativeOccurrences){$seen[$o.native_key]=$true}
    # Earlier dossiers may lack a source occurrence. Discover only actual PointEntity
    # occurrences, never apply point/transform getters to arbitrary CAM entities.
    foreach($e in @($script:Elements.GetElements($Document))|Select-Object -First 5000){
        $type=$script:Elements.GetTypeFullName($e)
        if($type -ne 'TopSolid.Kernel.DB.D3.Points.PointEntity' -or -not $entities.IsOccurrence($e)){continue}
        $key=Get-TsmWorkshopNativeKey $e;if($seen.ContainsKey($key)){continue}
        $nativeOccurrences+=@([pscustomobject]@{native_key=$key;definition_key=(Get-TsmWorkshopNativeKey $entities.GetOccurrenceDefinition($e));source_key=(Get-TsmWorkshopNativeKey $entities.GetOccurrenceSource($e))})
    }
    $budget=200
    foreach($asset in @($Assets|Where-Object {$_.group -eq 'Tools'})){
        $source=$asset.source_document_id;$cut=$asset.native_cutting
        if(-not $source -or $cut.source_document_id -cne $source -or $cut.units -ne 'mm' -or -not $asset.native_element_id){continue}
        $toolKey=$revision+'#'+$asset.native_element_id
        foreach($function in @($cut.functions)){
            foreach($pub in @($function.publications|Where-Object {$_.name -ceq 'PointCompensation'})){
                if(@($pub.published_point_mm).Count -ne 3 -or -not $pub.native_key.StartsWith($source+'#',[StringComparison]::Ordinal)){continue}
                foreach($occ in @($nativeOccurrences|Where-Object {$_.source_key -ceq $pub.native_key -and $_.definition_key -ceq $pub.native_key})){
                    if($budget-- -le 0){continue}
                    if($occ.native_key -cnotmatch ('^'+[regex]::Escape($revision)+'#([0-9]+)$')){continue}
                    $id=[TopSolid.Kernel.Automating.ElementId]::new($Document,[int]$matches[1])
                    try{
                        if(-not $script:Elements.Exists($id) -or [string]$geo.GetGeometryType($id) -ne 'Point' -or -not $entities.IsOccurrence($id)){continue}
                        if((Get-TsmWorkshopNativeKey $entities.GetOccurrenceDefinition($id)) -cne $pub.native_key -or (Get-TsmWorkshopNativeKey $entities.GetOccurrenceSource($id)) -cne $pub.native_key){continue}
                        $p=$geo.GetPointGeometry($id);$matrix=Convert-TsmWorkshopTransform $geo.GetOccurrenceDefinitionTransform($id)
                        if(-not $matrix){continue}
                        $result.candidates+=@([pscustomobject]@{asset=$asset.id;tool_key=$toolKey;source_document_id=$source;source_point_key=$pub.native_key;source_xyz_mm=@($pub.published_point_mm);cam_occurrence_key=$occ.native_key;cam_xyz_mm=@(($p.X*1000),($p.Y*1000),($p.Z*1000));transform=$matrix})
                    }catch{$result.errors+=@($occ.native_key+': '+$_.Exception.Message)}
                }
            }
        }
    }
    foreach($operation in $Operations){
        $usage=$operation.native_point_usage
        if($usage.document_id -cne $revision){continue}
        $asset=@($Assets|Where-Object {$_.id -ceq $operation.asset -and [string]$_.native_element_id -ceq [string]$usage.tool_element_id})
        foreach($point in @($usage.points)){
            $binding=$null
            try{
                if($point.key -cmatch ('^'+[regex]::Escape($revision)+'#([0-9]+)$')){
                    $id=[TopSolid.Kernel.Automating.ElementId]::new($Document,[int]$matches[1])
                    if($script:Elements.Exists($id) -and $script:Elements.GetTypeFullName($id) -eq 'TopSolid.Cam.NC.Kernel.DB.Tools.Entities.NCToolDrivenPointEntity'){
                        $comp=Read-TsmDrivenPointCompensation $id
                        $point|Add-Member -NotePropertyName compensation_mm -NotePropertyValue $comp -Force
                        if($asset.Count -eq 1){$binding=Resolve-TsmDrivenPointSource -Point $point -Candidates $result.candidates -Asset $operation.asset -ToolKey ($revision+'#'+$usage.tool_element_id) -Revision $revision}
                    }
                }
            }catch{$result.errors+=@($point.key+': '+$_.Exception.Message)}
            $point|Add-Member -NotePropertyName geometry -NotePropertyValue $binding -Force
            if($binding){$result.bound++}else{$result.unresolved++}
        }
    }
    if($budget -le 0){$result.errors+=@('Point occurrence read limit reached')}
    return [pscustomobject]$result
}
