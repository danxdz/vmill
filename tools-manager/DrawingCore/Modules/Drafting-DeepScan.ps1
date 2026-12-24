# Explicit diagnostic only. Never feeds values into inspection/CAP calculations.
function Convert-TsmDeepValue($value){
    if($null -eq $value){return $null}
    if($value.GetType().FullName -ceq 'TopSolid.Kernel.Automating.Real'){
        # StrictMode: read only properties that exist on this build's Real struct.
        $o=[ordered]@{si_value=$null;unit_type=$null;unit_symbol=$null;fields=[ordered]@{}}
        foreach($p in $value.GetType().GetProperties()){if($p.GetIndexParameters().Count -eq 0){try{$o.fields[$p.Name]=[string]$p.GetValue($value,$null)}catch{}}}
        foreach($p in $value.GetType().GetFields()){try{$o.fields[$p.Name]=[string]$p.GetValue($value)}catch{}}
        if($value.PSObject.Properties['Value']){$v=[double]$value.Value;if(-not [double]::IsNaN($v) -and -not [double]::IsInfinity($v)){$o.si_value=$v}}
        foreach($n in @('UnitType','Unit')){if($value.PSObject.Properties[$n]){$o.unit_type=[string]$value.$n;break}}
        if($value.PSObject.Properties['UnitSymbol']){$o.unit_symbol=[string]$value.UnitSymbol}
        return $o
    }
    if($value -is [double] -and ([double]::IsNaN($value) -or [double]::IsInfinity($value))){return $null}
    if($value -is [Collections.IEnumerable] -and $value -isnot [string]){return ,@($value|ForEach-Object {Convert-TsmDeepValue $_})}
    return Convert-TsmDraftRaw $value
}
function Invoke-TsmDeepRead($interface,$service,[string]$method,[string[]]$types,[object[]]$arguments,[switch]$Outputs){
    $entry=[ordered]@{status='unavailable';value=$null}
    try{
        if($null -eq $interface -or $null -eq $service){throw 'Service unavailable.'}
        $m=Get-TsmDraftMethod $interface $method $types -Outputs:$Outputs
        if($Outputs){
            $p=@($m.GetParameters());$a=New-Object 'object[]' $p.Count
            for($i=0;$i -lt $arguments.Count;$i++){$a[$i]=$arguments[$i]}
            for($i=$arguments.Count;$i -lt $p.Count;$i++){$t=$p[$i].ParameterType.GetElementType();if($t.IsValueType){$a[$i]=[Activator]::CreateInstance($t)}}
            [void](Invoke-TsmDraftGetter $m $service $a)
            $entry.value=[ordered]@{};for($i=$arguments.Count;$i -lt $p.Count;$i++){$entry.value[$p[$i].Name]=Convert-TsmDeepValue $a[$i]}
        }else{$entry.value=Convert-TsmDeepValue (Invoke-TsmDraftGetter $m $service $arguments)}
        $entry.status='read'
    }catch{Assert-TsmDraftIdle;$entry['error']=$_.Exception.GetBaseException().Message}
    return $entry
}
function Read-TsmDeepGeometric($at,$svc,$e){
    $r=[ordered]@{count=(Invoke-TsmDeepRead $at $svc 'GetGeometricToleranceTolerancesFrameCount' @('ElementId') @($e));frames=@();truncated=$false}
    if($r.count.status -ne 'read' -or $null -eq $r.count.value){return $r}
    $n=[int]$r.count.value;if($n -gt 32){$r.truncated=$true}
    for($i=0;$i -lt [Math]::Min(32,$n);$i++){
        $f=[ordered]@{index=$i;fields=[ordered]@{};datum_groups=@()};$r.frames+=@($f)
        foreach($m in @('GetGeometricToleranceFrameToleranceSymbolType','GetGeometricToleranceFrameToleranceZoneType','GetGeometricToleranceFrameToleranceValue','GetGeometricToleranceFrameModifierType','GetGeometricToleranceFrameOtherModifierType','GetGeometricToleranceFrameDatumFeatureSystemCount')){
            $f.fields[$m]=Invoke-TsmDeepRead $at $svc $m @('ElementId','Int32') @($e,$i)
        }
        $gcount=$f.fields['GetGeometricToleranceFrameDatumFeatureSystemCount'];if($gcount.status -ne 'read' -or $null -eq $gcount.value){continue}
        $ng=[int]$gcount.value;if($ng -gt 16){$r.truncated=$true}
        for($g=0;$g -lt [Math]::Min(16,$ng);$g++){
            $group=[ordered]@{index=$g;count=(Invoke-TsmDeepRead $at $svc 'GetGeometricToleranceFrameGroupDatumFeatureCount' @('ElementId','Int32','Int32') @($e,$i,$g));members=@()};$f.datum_groups+=@($group)
            if($group.count.status -ne 'read' -or $null -eq $group.count.value){continue}
            $nm=[int]$group.count.value;if($nm -gt 16){$r.truncated=$true}
            for($j=0;$j -lt [Math]::Min(16,$nm);$j++){$group.members+=@([ordered]@{index=$j;data=(Invoke-TsmDeepRead $at $svc 'GetGeometricToleranceDatumSystemGroupValues' @('ElementId','Int32','Int32','Int32') @($e,$i,$g,$j) -Outputs)})}
        }
    }
    return $r
}
function Invoke-TsmDraftDeepScan($record,$d,$els,$elType,$allElements,$typeOf,$propertyMethods,$ds,$views,$di,$dim,$annotationService,$at){
    $deep=[ordered]@{schema='spc-atelier-native-deep-scan/1';inventory=@();view_annotations=@();candidates=@();enum_values=[ordered]@{};warnings=@();candidate_limit=350;truncated=$false;status='running'}
    $record['deep_scan']=$deep
    $native=@{};$types=@{};$candidateIds=@{};$categories=@{};$vmap=@{}
    # Full inventory, not just elements whose class name matches Dimension.
    foreach($e in (Invoke-TsmDraftGetter $allElements $els @($d))){
        $id=[string]$e.Id;$native[$id]=$e
        try{$t=[string](Invoke-TsmDraftGetter $typeOf $els @($e));$types[$id]=$t;$deep.inventory+=@([ordered]@{id=$id;native_type=$t})}catch{Assert-TsmDraftIdle;$deep.warnings+=@('Type '+$id+': '+$_.Exception.Message);continue}
        if($t -match '^TopSolid\.Cad\.(Drafting|Design)\.DB\.' -and $t -match 'Dimension|Tolerance|Annotation|Chamfer|Detailing|Datum|SurfaceFinish|Drilling|Bending|Weld|Knurl|EdgeState|IndexText|Note|RichText' -and $t -notmatch 'Style|Folder|OptionSet|Creation$'){$candidateIds[$id]=$true}
    }
    if($at){foreach($n in @('AnnotationType','ToleranceSymbolType','ModifierType','ToleranceZoneType')){
        foreach($asm in @($at.Assembly,$elType.Assembly)){foreach($t in @($asm.GetExportedTypes()|Where-Object {$_.IsEnum -and $_.Name -ceq $n})){$deep.enum_values[$t.FullName]=@([Enum]::GetNames($t))}}
    }}
    foreach($v in (Invoke-TsmDraftGetter $views $ds @($d))){
        $vid=[string]$v.Id;$vr=[ordered]@{view_id=$vid;lists=[ordered]@{}};$deep.view_annotations+=@($vr)
        foreach($m in @('GetAnnotations','GetTolerancingAnnotations','GetSurfaceFinishAnnotations')){
            $vr.lists[$m]=[ordered]@{status='unavailable';ids=@()}
            try{
                if(-not $at -or -not $annotationService){throw 'Annotation service unavailable.'}
                $getter=Get-TsmDraftMethod $at $m @('ElementId')
                if(-not $getter.ReturnType.IsGenericType -or $getter.ReturnType.GetGenericArguments()[0].Name -cne 'ElementId'){throw 'Unexpected element list signature.'}
                foreach($e in (Invoke-TsmDraftGetter $getter $annotationService @($v))){
                    $id=[string]$e.Id;$native[$id]=$e;$candidateIds[$id]=$true;$vr.lists[$m].ids+=@($id)
                    if(-not $vmap.ContainsKey($id)){$vmap[$id]=@()};if($vmap[$id] -notcontains $vid){$vmap[$id]+= $vid}
                    if(-not $categories.ContainsKey($id)){$categories[$id]=@()};if($categories[$id] -notcontains $m){$categories[$id]+= $m}
                };$vr.lists[$m].status='read'
            }catch{Assert-TsmDraftIdle;$vr.lists[$m]['error']=$_.Exception.GetBaseException().Message}
        }
    }
    $deep['candidate_count']=$candidateIds.Count;if($candidateIds.Count -gt $deep.candidate_limit){$deep.truncated=$true}
    # Prioritize actual chamfer objects, then all view annotations, then internal table objects.
    $orderedIds=@($candidateIds.Keys|Sort-Object @{Expression={if($types[$_] -match 'ChamferTextEntity$'){0}elseif($vmap.ContainsKey($_)){1}else{2}}},@{Expression={$_}})
    foreach($id in ($orderedIds|Select-Object -First $deep.candidate_limit)){
        $e=$native[$id];$t=$types[$id];if(-not $t){$t=[string](Invoke-TsmDraftGetter $typeOf $els @($e))}
        Write-TsmDraftStage ('Scan natif '+$id+' : '+($t -split '\.')[-1])
        $entry=[ordered]@{id=$id;native_type=$t;view_ids=@($vmap[$id]|Where-Object {$_});sources=@($categories[$id]|Where-Object {$_});fields=[ordered]@{};relations=[ordered]@{}}
        $deep.candidates+=@($entry)
        foreach($m in @('GetName','GetFriendlyName','GetDescription','GetComment','GetTypeGuid')){$entry.fields[$m]=Invoke-TsmDeepRead $elType $els $m @('ElementId') @($e)}
        foreach($m in @('GetOwner','GetParent','GetConstituents')){$entry.relations[$m]=Invoke-TsmDeepRead $elType $els $m @('ElementId') @($e)}
        $entry['properties']=Read-TsmDraftPropertyEvidence $propertyMethods $els $e -AllProperties
        $entry['annotation_type']=Invoke-TsmDeepRead $at $annotationService 'GetAnnotationType' @('ElementId') @($e)
        if($t -match 'GeometricTolerance[^.]*Entity$' -and $t -notmatch 'Style|Folder'){$entry['geometric_tolerance']=Read-TsmDeepGeometric $at $annotationService $e}
        if($t -match 'SurfaceFinish.*Entity$' -or $entry.sources -contains 'GetSurfaceFinishAnnotations'){$entry['surface_finish']=Invoke-TsmDeepRead $at $annotationService 'GetSurfaceFinishText' @('ElementId') @($e)}
        # Explicit diagnostic of the actual ChamferTextEntity classes, even when Unclassified.
        if($t -match '(?:ChamferText|CellContentDimension|AngularDimension|CircleDimension|HalfPartDimension)Entity$'){
            $entry['dimension_data']=Invoke-TsmDeepRead $dim $di 'GetDimensionData' @('ElementId') @($e) -Outputs
            $entry['secondary_data']=Invoke-TsmDeepRead $dim $di 'GetDimensionSecondaryData' @('ElementId') @($e) -Outputs
            if($entry.dimension_data.status -eq 'read' -and $null -eq $entry.dimension_data.value.outValue -and [string]::IsNullOrWhiteSpace([string]$entry.dimension_data.value.outDisplayedText)){
                $entry.dimension_data.status='empty-native-value'
            }
        }
    }
    $deep.status=if($deep.truncated){'partial-limit'}else{'completed-review-required'}
}
