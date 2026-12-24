# System-derived catalog: no name-pattern classification, guessed types or value extraction.
# Only metadata and explicitly approved inventory getters are used.
function Get-TsmCatalogParameters($method){
    foreach($p in $method.GetParameters()){
        [ordered]@{name=$p.Name;type=$p.ParameterType.ToString();out=$p.IsOut;by_ref=$p.ParameterType.IsByRef;optional=$p.IsOptional}
    }
}
function Get-TsmNativeApiCatalog([Reflection.Assembly[]]$Assemblies){
    $result=[ordered]@{status='complete';assemblies=@();warnings=@()}
    $flags=[Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Instance -bor [Reflection.BindingFlags]::Static -bor [Reflection.BindingFlags]::DeclaredOnly
    foreach($asm in $Assemblies){
        $types=New-Object 'System.Collections.Generic.List[object]'
        $entry=[ordered]@{name=$asm.FullName;type_count=0;types=@();status='complete';warnings=@()}
        $result.assemblies+=@($entry)
        try{$exported=@($asm.GetExportedTypes() | Sort-Object FullName)}catch{
            $entry.status='partial';$entry.warnings+=@($_.Exception.GetBaseException().Message);$result.status='partial';continue
        }
        foreach($t in $exported){
            $r=[ordered]@{full_name=$t.FullName;kind=$(if($t.IsEnum){'enum'}elseif($t.IsInterface){'interface'}elseif($t.IsValueType){'struct'}elseif($t.IsClass){'class'}else{'other'});base_type=$null;interfaces=@();enum_underlying_type=$null;enum_values=@();methods=@();properties=@();fields=@();constructors=@();status='complete'}
            $types.Add($r)
            try{
                if($t.BaseType){$r.base_type=$t.BaseType.ToString()}
                $r.interfaces=@($t.GetInterfaces()|ForEach-Object {$_.ToString()}|Sort-Object)
                if($t.IsEnum){
                    $r.enum_underlying_type=[Enum]::GetUnderlyingType($t).FullName
                    $r.enum_values=@(foreach($n in [Enum]::GetNames($t)){
                        [ordered]@{name=$n;numeric_value=([Enum]::Parse($t,$n).ToString('D'))}
                    })
                }
                $r.methods=@(foreach($m in ($t.GetMethods($flags)|Sort-Object Name)){
                    [ordered]@{name=$m.Name;returns=$m.ReturnType.ToString();static=$m.IsStatic;parameters=@(Get-TsmCatalogParameters $m)}
                })
                $r.properties=@(foreach($p in ($t.GetProperties($flags)|Sort-Object Name)){
                    [ordered]@{name=$p.Name;type=$p.PropertyType.ToString();public_getter=($null -ne $p.GetGetMethod());public_setter=($null -ne $p.GetSetMethod());index_parameters=@($p.GetIndexParameters()|ForEach-Object {[ordered]@{name=$_.Name;type=$_.ParameterType.ToString()}})}
                })
                $r.fields=@(foreach($f in ($t.GetFields($flags)|Sort-Object Name)){
                    [ordered]@{name=$f.Name;type=$f.FieldType.ToString();static=$f.IsStatic;literal=$f.IsLiteral}
                })
                $r.constructors=@(foreach($c in $t.GetConstructors($flags)){[ordered]@{parameters=@(Get-TsmCatalogParameters $c)}})
            }catch{$r.status='partial';$r['error']=$_.Exception.GetBaseException().Message;$entry.status='partial';$result.status='partial'}
        }
        $entry.types=$types.ToArray();$entry.type_count=$types.Count
    }
    return $result
}
function Get-TsmCatalogElementList($interface,$service,[string]$name,[string]$inputType,$argument){
    $r=[ordered]@{status='unavailable';elements=@()}
    try{
        if($null -eq $service -or $null -eq $interface){throw 'Service unavailable.'}
        $m=Get-TsmDraftMethod $interface $name @($inputType)
        if(-not $m.ReturnType.IsGenericType -or $m.ReturnType.GetGenericTypeDefinition().FullName -cne 'System.Collections.Generic.List`1' -or $m.ReturnType.GetGenericArguments()[0].FullName -cne 'TopSolid.Kernel.Automating.ElementId'){throw 'Unexpected element list signature.'}
        # Same list-enumeration contract used by the validated drafting reader.
        $r.elements=@(foreach($e in (Invoke-TsmDraftGetter $m $service @($argument))){$e})
        $r.status='read'
    }catch{Assert-TsmDraftIdle;$r['error']=$_.Exception.GetBaseException().Message}
    return $r
}
function Add-TsmCatalogMembership($list,$registry,[string]$source,[string]$viewId){
    $ids=New-Object 'System.Collections.Generic.List[string]'
    foreach($element in $list.elements){
        if($null -eq $element){continue}
        $id=[string]$element.Id
        if(-not $registry.ContainsKey($id)){$registry[$id]=[ordered]@{element=$element;sources=@();view_ids=@();annotation=$false}}
        $r=$registry[$id]
        if($r.sources -cnotcontains $source){$r.sources+=@($source)}
        if($viewId -and $r.view_ids -cnotcontains $viewId){$r.view_ids+=@($viewId)}
        if(@('GetAnnotations','GetTolerancingAnnotations','GetSurfaceFinishAnnotations') -ccontains $source){$r.annotation=$true}
        $ids.Add($id)
    }
    $out=[ordered]@{status=$list.status;ids=$ids.ToArray()}
    if($list.Contains('error')){$out['error']=$list.error}
    return $out
}
function Invoke-TsmNativeElementCatalog($record,$d,$els,$elType,$ds,$dt,$di,$dim,$ts,$tt,$annotationService,$at){
    $c=[ordered]@{schema='spc-atelier-native-element-catalog/1';status='running';inventory=@();types=@();lists=[ordered]@{};view_lists=@();warnings=@();element_count=0;distinct_type_count=0}
    $record['native_catalog']=$c
    $registry=@{}
    $all=Get-TsmCatalogElementList $elType $els 'GetElements' 'DocumentId' $d
    $c.lists['GetElements']=Add-TsmCatalogMembership $all $registry 'GetElements' ''
    $views=Get-TsmCatalogElementList $dt $ds 'GetDraftingViews' 'DocumentId' $d
    $c.lists['GetDraftingViews']=Add-TsmCatalogMembership $views $registry 'GetDraftingViews' ''
    $tables=Get-TsmCatalogElementList $tt $ts 'GetDraftTables' 'DocumentId' $d
    $c.lists['GetDraftTables']=Add-TsmCatalogMembership $tables $registry 'GetDraftTables' ''
    foreach($view in $views.elements){
        $vid=[string]$view.Id;$v=[ordered]@{view_id=$vid;lists=[ordered]@{}}
        $c.view_lists+=@($v)
        $l=Get-TsmCatalogElementList $dim $di 'GetDimensions' 'ElementId' $view
        $v.lists['GetDimensions']=Add-TsmCatalogMembership $l $registry 'GetDimensions' $vid
        foreach($method in @('GetAnnotations','GetTolerancingAnnotations','GetSurfaceFinishAnnotations')){
            $l=Get-TsmCatalogElementList $at $annotationService $method 'ElementId' $view
            $v.lists[$method]=Add-TsmCatalogMembership $l $registry $method $vid
        }
    }
    $typeOf=Get-TsmDraftMethod $elType 'GetTypeFullName' @('ElementId')
    $guidOf=Get-TsmDraftMethod $elType 'GetTypeGuid' @('ElementId')
    if($typeOf.ReturnType -ne [string] -or $guidOf.ReturnType -ne [guid]){throw 'Native identity getter signatures differ.'}
    $annotationType=$null
    try{if($at -and $annotationService){$annotationType=Get-TsmDraftMethod $at 'GetAnnotationType' @('ElementId');if($annotationType.ReturnType.FullName -cne 'TopSolid.Cad.Drafting.Automating.AnnotationType'){$annotationType=$null}}}catch{$c.warnings+=@($_.Exception.GetBaseException().Message)}
    $inventory=New-Object 'System.Collections.Generic.List[object]';$typeGroups=@{};$partial=$false;$n=0
    foreach($id in ($registry.Keys | Sort-Object)){
        $n++;if($n -eq 1 -or $n % 100 -eq 0){Write-TsmDraftStage ('Catalogue natif : '+$n+' / '+$registry.Count)}
        $r=$registry[$id];$e=$r.element
        $row=[ordered]@{id=$id;native_type=$null;native_type_guid=$null;sources=$r.sources;view_ids=$r.view_ids;annotation_type=$null;annotation_status='not-listed-as-annotation';status='read';errors=@()}
        try{$row.native_type=[string](Invoke-TsmDraftGetter $typeOf $els @($e));if(-not $row.native_type){throw 'Empty native type.'}}catch{Assert-TsmDraftIdle;$row.errors+=@('GetTypeFullName: '+$_.Exception.GetBaseException().Message);$row.status='partial'}
        try{$g=Invoke-TsmDraftGetter $guidOf $els @($e);if($null -eq $g -or [guid]$g -eq [guid]::Empty){throw 'Empty native type GUID.'};$row.native_type_guid=([guid]$g).ToString('D')}catch{Assert-TsmDraftIdle;$row.errors+=@('GetTypeGuid: '+$_.Exception.GetBaseException().Message);$row.status='partial'}
        if($r.annotation){
            try{if(-not $annotationType){throw 'Annotation enum getter unavailable.'};$a=Invoke-TsmDraftGetter $annotationType $annotationService @($e);if($null -eq $a){throw 'Empty annotation type.'};$row.annotation_type=[string]$a;$row.annotation_status='read'}catch{Assert-TsmDraftIdle;$row.annotation_status='unavailable';$row.errors+=@('GetAnnotationType: '+$_.Exception.GetBaseException().Message);$row.status='partial'}
        }
        if($row.status -ne 'read'){$partial=$true}
        $inventory.Add($row)
        if($row.native_type -and $row.native_type_guid){
            $key=$row.native_type_guid+'|'+$row.native_type
            if(-not $typeGroups.ContainsKey($key)){$typeGroups[$key]=[ordered]@{native_type_guid=$row.native_type_guid;native_type=$row.native_type;count=0;example_id=$id;annotation_values=@();sources=@()}}
            $group=$typeGroups[$key];$group.count++
            if($row.annotation_status -eq 'read' -and $group.annotation_values -cnotcontains $row.annotation_type){$group.annotation_values+=@($row.annotation_type)}
            foreach($s in $row.sources){if($group.sources -cnotcontains $s){$group.sources+=@($s)}}
        }
    }
    $c.inventory=$inventory.ToArray();$c.element_count=$inventory.Count
    $c.types=@($typeGroups.Values | Sort-Object {$_.native_type});$c.distinct_type_count=$c.types.Count
    foreach($l in $c.lists.Values){if($l.status -ne 'read'){$partial=$true}}
    foreach($v in $c.view_lists){foreach($l in $v.lists.Values){if($l.status -ne 'read'){$partial=$true}}}
    $c.status=if($partial){'partial'}else{'complete'}
    Write-TsmDraftStage ('Catalogue : '+$c.element_count+' éléments / '+$c.distinct_type_count+' types natifs confirmés')
}
