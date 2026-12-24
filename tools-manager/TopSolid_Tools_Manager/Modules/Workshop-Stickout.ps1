# Read-only source interface frames. A CAM length alone never invents dimension endpoints.
function Get-TsmWorkshopToolInterfaces {
    param($Document,[string]$Asset)
    $docs=[TopSolid.Kernel.Automating.TopSolidHost]::Documents;$els=[TopSolid.Kernel.Automating.TopSolidHost]::Elements;$ent=[TopSolid.Kernel.Automating.TopSolidHost]::Entities;$geo=[TopSolid.Kernel.Automating.TopSolidHost]::Geometries3D;$asm=[TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Assemblies
    $revision=Get-TsmWorkshopRevision $Document
    foreach($occ in @($els.GetElements($Document))|Select-Object -First 3000){
        if(-not ($asm.IsAssemblyOccurrence($occ) -or $asm.IsPartOccurrence($occ))){continue}
        $def=$asm.GetOccurrenceDefinition($occ);$matrix=Convert-TsmWorkshopTransform $geo.GetOccurrenceDefinitionTransform($occ)
        foreach($fn in @($ent.GetFunctions($def))|Select-Object -First 80){foreach($pub in @($ent.GetFunctionPublishings($fn))){
            if($els.GetTypeFullName($pub) -notmatch 'PublishingFrameEntity$'){continue}
            $smart=$geo.GetFramePublishingDefinition($pub);$frame=$null
            if([string]$smart.Type -eq 'Basic'){$frame=Convert-TsmWorkshopFrame $smart.Geometry}elseif(-not $smart.ElementId.IsEmpty){$frame=Convert-TsmWorkshopFrame $geo.GetFrameGeometry($smart.ElementId)}
            [pscustomobject]@{asset=$Asset;source_document_id=$revision;occurrence_key=(Get-TsmWorkshopNativeKey $occ);component_document_id=(Get-TsmWorkshopRevision $def);component_name=$docs.GetName($def);transform=$matrix;function_key=(Get-TsmWorkshopNativeKey $fn);definition=$docs.GetName($ent.GetFunctionDefinition($fn));publication_key=(Get-TsmWorkshopNativeKey $pub);publication_name=$els.GetName($pub);frame=$frame}
        }}
    }
}
function Resolve-TsmWorkshopStickout {
    param($Asset,$Tool,[array]$Interfaces,[string]$CamRevision)
    $out=[ordered]@{schema='tsm-native-stickout/1';asset=$Asset.id;source_document_id=$Asset.source_document_id;cam_document_id=$CamRevision;tool_key=($CamRevision+'#'+$Asset.native_element_id);units='mm';status='unresolved';value_mm=$null;points=@();anchors=@();method='Native cutting origin to cylindrical shank interface; exact CAM ShankDistance agreement'}
    $parameters=@($Tool.cam_parameter_rows|Where-Object {$_.FullName -ceq '$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.ShankDistance' -and $_.OwnerDocumentId -ceq $CamRevision -and [string]$_.OwnerElementId -ceq [string]$Asset.native_element_id})
    if($parameters.Count -ne 1 -or $parameters[0].InvariantValue -cnotmatch '^([0-9]+(?:[.,][0-9]+)?)\s*mm$'){return [pscustomobject]$out}
    $value=[double]::Parse($matches[1].Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture);$out.value_mm=$value
    $rows=@($Interfaces|Where-Object {$_.asset -ceq $Asset.id -and $_.source_document_id -ceq $Asset.source_document_id -and $_.occurrence_key.StartsWith($Asset.source_document_id+'#',[StringComparison]::Ordinal) -and $_.publication_key.StartsWith($_.component_document_id+'#',[StringComparison]::Ordinal) -and (Test-TsmPointRigidMatrix $_.transform) -and (Test-TsmPointRigidMatrix $_.frame)})
    $pairs=@(foreach($a in @($rows|Where-Object {$_.definition -ceq 'Cylindrical Tooling Shank' -and $_.publication_name -ceq 'ToolingSystemFrame'})){foreach($b in @($rows|Where-Object {$_.publication_name -ceq 'CuttingEdgeOrigin' -and $_.occurrence_key -ceq $a.occurrence_key -and $_.component_document_id -ceq $a.component_document_id})){
        $points=@(foreach($r in @($b,$a)){ $p=@($r.frame[3],$r.frame[7],$r.frame[11]);$m=$r.transform;,@(0..2|ForEach-Object {$i=$_;$m[4*$i]*$p[0]+$m[4*$i+1]*$p[1]+$m[4*$i+2]*$p[2]+$m[4*$i+3]}) })
        $distance=[math]::Sqrt([math]::Pow($points[1][0]-$points[0][0],2)+[math]::Pow($points[1][1]-$points[0][1],2)+[math]::Pow($points[1][2]-$points[0][2],2))
        if($value -gt 0 -and [math]::Abs($value-$distance) -lt 0.001){[pscustomobject]@{points=$points;anchors=@($b,$a)}}
    }})
    if($pairs.Count -eq 1){$out.status='native_geometry_checked';$out.points=$pairs[0].points;$out.anchors=$pairs[0].anchors}elseif($pairs.Count -gt 1){$out.status='ambiguous'}else{$out.status='source_geometry_differs'}
    return [pscustomobject]$out
}
