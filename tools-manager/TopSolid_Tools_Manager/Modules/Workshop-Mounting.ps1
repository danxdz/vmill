# Read-only workshop attachment inventory. No write APIs, PDM saves or UI commands.
# Full CAM revision and element IDs; source occurrence transforms are candidates, never certified mounts.
function Get-TsmWorkshopRevision {
    param($Document)
    if($null -eq $Document -or $Document.IsEmpty){return ''}
    try{return [string]$Document.PdmDocumentId}catch{return ''}
}
function Get-TsmWorkshopNativeKey {
    param($Element)
    if($null -eq $Element -or $Element.IsEmpty){return ''}
    $revision=Get-TsmWorkshopRevision $Element.DocumentId
    if(-not $revision -or -not $Element.Id){return ''}
    return ($revision+'#'+[string]$Element.Id)
}
function Convert-TsmWorkshopTransform {
    param($Transform)
    if($null -eq $Transform){return $null}
    # TopSolid API length units are metres. Only rigid zero-projective transforms are accepted.
    $props=@('R00','R01','R02','R10','R11','R12','R20','R21','R22','Tx','Ty','Tz','Px','Py','Pz','Si')
    foreach($p in $props){if($null -eq $Transform.PSObject.Properties[$p]){return $null};$v=[double]$Transform.$p;if([double]::IsNaN($v) -or [double]::IsInfinity($v)){return $null}}
    if([math]::Abs($Transform.Si-1) -gt 1e-8 -or [math]::Abs($Transform.Px) -gt 1e-9 -or [math]::Abs($Transform.Py) -gt 1e-9 -or [math]::Abs($Transform.Pz) -gt 1e-9){return $null}
    return ,@([double]$Transform.R00,[double]$Transform.R01,[double]$Transform.R02,([double]$Transform.Tx*1000),[double]$Transform.R10,[double]$Transform.R11,[double]$Transform.R12,([double]$Transform.Ty*1000),[double]$Transform.R20,[double]$Transform.R21,[double]$Transform.R22,([double]$Transform.Tz*1000),0,0,0,1)
}
function Get-TsmWorkshopMountEvidence {
    param($Document,[array]$Assets,[string]$MachineName)
    $revision=Get-TsmWorkshopRevision $Document
    if(-not $revision){throw 'CAM revision is unavailable.'}
    $e=[ordered]@{schema='tsm-mounting-evidence/1';cam_document_id=$revision;machine=$MachineName;units='mm';matrix_convention='row-major source definition to CAM, candidate only';tools=@();holders=@();part_holders=@();parts=@();occurrences=@();collision_ready=$false;warnings=@()}
    $machineApi=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Machines
    $pocketApi=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Pockets
    $machine=$script:CamDocuments.GetMachine($Document)
    if($null -eq $machine -or $machine.IsEmpty){throw 'Selected CAM has no machine.'}
    $toolByKey=@{};$sourceByKey=@{}
    foreach($a in $Assets){if($a.group -eq 'Tools' -and $a.native_element_id){$sourceByKey[[string]$a.native_element_id]=[string]$a.source_document_id}}
    foreach($tool in @($script:CamDocuments.GetTools($Document,$false))){
        $k=Get-TsmWorkshopNativeKey $tool;if(-not $k -or -not $k.StartsWith($revision+'#') -or $toolByKey.ContainsKey($k)){continue}
        $pos='';$carrier='';$source=$sourceByKey[[string]$tool.Id]
        if(-not $source){try{$sd=$script:Documents.GetDocument($script:CamTools.GetPdmId($tool));$source=Get-TsmWorkshopRevision $sd}catch{}}
        try{foreach($p in @($script:CamTools.GetParameters($tool))){
            $n=[string]$script:CamParameters.GetFullName($p)
            if($n -match '\.(PocketDescription|MountingToolElement)$'){
                $raw=$script:CamParameters.GetValue($p);$val=[string]$raw.Value
                if(-not $val){$val=[string]$script:CamParameters.ToStringValue($p)}
                if($n.EndsWith('.PocketDescription')){$pos=$val -replace '\s',''}else{$carrier=$val}
            }
        }}catch{$e.warnings+=@('Tool parameters '+$k+': '+$_.Exception.Message)}
        $role=if($carrier -match '(?i)magazin|magasin|virtual|virtuel'){'magazine'}elseif($carrier -match '(?i)turret|tourelle|revolver'){'turret'}elseif($carrier -match '(?i)spindle|broche|spindel'){'spindle'}else{'unknown'}
        $toolByKey[$k]=[ordered]@{native_key=$k;element_id=[string]$tool.Id;source_document_id=[string]$source;logical_position=$pos;carrier=$carrier;role=$role;pockets=@();candidates=@();mounted_transform=$null;status='unresolved'}
    }
    $holderMap=@{};$pocketMap=@{}
    foreach($kind in @('toolholder','magazine')){
        try{$holders=if($kind -eq 'toolholder'){@($machineApi.GetToolHolders($machine))}else{@($machineApi.GetMagazines($machine))}}catch{$e.warnings+=@('Holder read: '+$_.Exception.Message);continue}
        foreach($h in $holders){$hk=Get-TsmWorkshopNativeKey $h;if(-not $hk){continue}
            if(-not $holderMap.ContainsKey($hk)){$holderMap[$hk]=[ordered]@{native_key=$hk;name=(Safe-CamName $h);roles=@()}}
            $holderMap[$hk].roles+=@($kind)
            try{foreach($p in @($machineApi.GetPockets($h))){$pk=Get-TsmWorkshopNativeKey $p;if(-not $pk){continue}
                if($pocketMap.ContainsKey($pk)){if($pocketMap[$pk].holder_keys -notcontains $hk){$pocketMap[$pk].holder_keys+=@($hk)};continue}
                $pocketMap[$pk]=[ordered]@{native_key=$pk;name=(Safe-CamName $p);holder_keys=@();tool_keys=@()}
                $slot=$pocketMap[$pk];if($slot.holder_keys -notcontains $hk){$slot.holder_keys+=@($hk)}
                try{foreach($t in @($pocketApi.GetTool($p))){$tk=Get-TsmWorkshopNativeKey $t;if($tk -and $slot.tool_keys -notcontains $tk){$slot.tool_keys+=@($tk)}}}catch{$e.warnings+=@('Pocket '+$pk+': '+$_.Exception.Message)}
            }}catch{$e.warnings+=@('Pockets '+$hk+': '+$_.Exception.Message)}
        }
    }
    foreach($t in $toolByKey.Values){$t.pockets=@($pocketMap.Values|Where-Object {$_.tool_keys -contains $t.native_key});if($t.role -eq 'unknown' -and $t.pockets.Count -eq 1){$roles=@($t.pockets[0].holder_keys|ForEach-Object {$holderMap[$_].roles}|Select-Object -Unique);if($roles.Count -eq 1 -and $roles[0] -eq 'magazine'){$t.role='magazine'}};$t.status=if($t.role -eq 'magazine'){'stored'}elseif($t.pockets.Count -eq 1){'pocket_known_transform_unverified'}else{'unresolved'}}
    $e.tools=@($toolByKey.Values);$e.holders=@($holderMap.Values)
    try{$e.part_holders=@($machineApi.GetPartHolders($machine)|ForEach-Object {Get-TsmWorkshopNativeKey $_}|Where-Object {$_}|Select-Object -Unique)}catch{$e.warnings+=@('Part holders: '+$_.Exception.Message)}
    try{$e.parts=@($script:CamDocuments.GetParts($Document)|ForEach-Object {[ordered]@{native_key=(Get-TsmWorkshopNativeKey $_);name=(Safe-CamName $_);holder_key=$null}})}catch{$e.warnings+=@('CAM parts: '+$_.Exception.Message)}
    # One bounded pass over current CAM elements; do not recurse through library definitions.
    # Source matches are evidence only, even when there is exactly one instance.
    try{
        $wanted=@{};foreach($a in $Assets){if($a.source_document_id){$wanted[[string]$a.source_document_id]=$true}}
        $seen=@{};$elements=@($script:Elements.GetElements($Document));$occurrences=New-Object 'System.Collections.Generic.List[object]';$limit=5000
        $scan=[ordered]@{total_elements=$elements.Count;limit=$limit;visited=0;definition_read_errors=0;parameter_entities_skipped=0;matched_sources=0;transform_rejections=@();rejections_truncated=$false};$e['occurrence_scan']=$scan
        if($elements.Count -gt $limit){$e.warnings+=@('Occurrence read capped at '+$limit+' CAM elements. Partial evidence.')}
        foreach($el in @($elements|Select-Object -First $limit)){
            $ek=Get-TsmWorkshopNativeKey $el;if(-not $ek -or $seen.ContainsKey($ek) -or -not $ek.StartsWith($revision+'#')){continue};$seen[$ek]=$true;$scan.visited++
            try{$nativeType=[string]$script:Elements.GetTypeFullName($el);if($nativeType -match '\.Parameters\.'){$scan.parameter_entities_skipped++;continue};if($nativeType -notmatch '\.D3\.(Points|Axes|Frames|Planes|Shapes|Profiles|Curves)\..*Entity$|^TopSolid\.Cad\.Design\.DB\.(AssemblyEntity|PartEntity)$'){continue};if(-not $script:Entities.IsOccurrence($el)){continue}}catch{$scan.definition_read_errors++;continue}
            try{$definition=$script:Entities.GetOccurrenceDefinition($el);if($null -eq $definition -or $definition.IsEmpty){continue};$dk=Get-TsmWorkshopNativeKey $definition;$dd=Get-TsmWorkshopRevision $definition.DocumentId;if(-not $wanted.ContainsKey($dd)){continue}
                $scan.matched_sources++;$matrix=$null;$reason=''
                if($nativeType -eq 'TopSolid.Kernel.DB.D3.Shapes.ShapeEntity'){$reason='Shape occurrence: definition transform not exposed for ShapeEntity (not a GeometricEntity)'}else{try{$matrix=Convert-TsmWorkshopTransform ($script:Geo.GetOccurrenceDefinitionTransform($el));if($null -eq $matrix){$reason='Null or unsupported non-rigid transform'}}catch{$reason=$_.Exception.Message}}
                if($null -eq $matrix){if($scan.transform_rejections.Count -lt 250){$scan.transform_rejections+=@([ordered]@{native_key=$ek;definition_key=$dk;name=(Safe-CamName $el);reason=$reason})}else{$scan.rejections_truncated=$true};continue}
                $sourceKey='';$sourceMatrix=$null;$parentKey='';try{$sourceKey=Get-TsmWorkshopNativeKey ($script:Entities.GetOccurrenceSource($el));$sourceMatrix=Convert-TsmWorkshopTransform ($script:Geo.GetOccurrenceSourceTransform($el))}catch{};try{$parentKey=Get-TsmWorkshopNativeKey ($script:Elements.GetParent($el))}catch{}
                $occurrences.Add([ordered]@{native_key=$ek;name=(Safe-CamName $el);source_key=$sourceKey;definition_key=$dk;definition_transform=$matrix;source_transform=$sourceMatrix;parent_key=$parentKey})
            }catch{$scan.definition_read_errors++}
        }
        $e.occurrences=@($occurrences.ToArray())
    }catch{$e.warnings+=@('Occurrence enumeration: '+$_.Exception.Message)}
    return $e
}

# Public API: native reference frames in the same source document as the exported geometry.
# Retain revision + element identity and do not infer axial/radial or CAM mounting from names.
function Convert-TsmWorkshopFrame {
    param($Frame)
    if($null -eq $Frame){return $null}
    $x=$Frame.XDirection;$y=$Frame.YDirection;$z=$Frame.ZDirection;$o=$Frame.Origin
    return ,@([double]$x.X,[double]$y.X,[double]$z.X,([double]$o.X*1000),[double]$x.Y,[double]$y.Y,[double]$z.Y,([double]$o.Y*1000),[double]$x.Z,[double]$y.Z,[double]$z.Z,([double]$o.Z*1000),0,0,0,1)
}
# Cache only complete native frame reads, scoped to one export and exact revision.
function Get-TsmWorkshopDocumentFrames {
 param($Document)
 if($null -eq $Document -or $Document.IsEmpty){return}
 $revision=Get-TsmWorkshopRevision $Document
 if(-not $revision){return}
 $cache=$script:TsmExportFrameCache
 if($null -ne $cache -and $cache.ContainsKey($revision)){return $cache[$revision]}
 $state=@{Complete=$true}
 $frames=@(Get-TsmWorkshopDocumentFramesCore -Document $Document -ReadState $state)
 if($null -ne $cache -and $state.Complete){$cache[$revision]=$frames}
 return $frames
}
function Get-TsmWorkshopDocumentFramesCore {
    param($Document,[hashtable]$ReadState)
    if($null -eq $Document -or $Document.IsEmpty){return}
    $revision=Get-TsmWorkshopRevision $Document
    if(-not $revision){return}
    foreach($frameId in @($script:Geo.GetFrames($Document) | Select-Object -First 1000)){
        try{
            $f=$script:Geo.GetFrameGeometry($frameId)
            $m=Convert-TsmWorkshopFrame $f
            $key=Get-TsmWorkshopNativeKey $frameId
            if($key -and $key.StartsWith($revision+'#')){[pscustomobject]@{native_key=$key;name=(Safe-CamName $frameId);matrix=$m;scope='source_document_mm'}}
        }catch{$ReadState.Complete=$false;Write-Log ('Workshop frame: '+$_.Exception.Message) 'WARN'}
    }
    # Published tooling interfaces can be more useful than arbitrary construction frames.
    try{foreach($fn in @($script:Entities.GetFunctions($Document))){
        foreach($pub in @($script:Entities.GetFunctionPublishings($fn))){
            $name=[string]$script:Elements.GetName($pub)
            if($name -ne 'ToolingSystemFrame'){continue}
            try{$smart=$script:Geo.GetFramePublishingDefinition($pub);$m=Convert-TsmWorkshopFrame $smart.Geometry;$key=Get-TsmWorkshopNativeKey $pub
                if($key -and $key.StartsWith($revision+'#')){[pscustomobject]@{native_key=$key;name=('ToolingSystemFrame · '+(Safe-CamName $fn));matrix=$m;scope='source_document_mm'}}
            }catch{$ReadState.Complete=$false;Write-Log ('Workshop published frame: '+$_.Exception.Message) 'WARN'}
        }
    }}catch{$ReadState.Complete=$false;Write-Log ('Workshop publishing inventory: '+$_.Exception.Message) 'WARN'}
}


# Read-only native tool creation subtree. A common library revision/name alone is NOT an attachment.
function Get-TsmWorkshopCreationMounts {
    param($Document,$Evidence,[array]$Assets,$Step,[string]$Root,[hashtable]$Budget)
    $result=[ordered]@{schema='tsm-native-creation-mounts/1';cam_document_id=(Get-TsmWorkshopRevision $Document);tools=@();warnings=@()}
    $newAssets=New-Object 'System.Collections.Generic.List[object]'
    $exported=@{};$serial=0
    if($Budget.Busy){$result.warnings+=@('Native CAD assembly read skipped: export busy');return [pscustomobject]@{evidence=$result;assets=@()}}
    if($null -eq $script:Assemblies){$reason=[string]$script:DesignLastError;if(-not $reason){$reason='Assemblies service is null'};$result.warnings+=@('CAD assembly read service unavailable: '+$reason);return [pscustomobject]@{evidence=$result;assets=@()}}
    $nativeTools=@($script:CamDocuments.GetTools($Document,$false))
    $owners=@{};$creationByTool=@{}
    foreach($tool in $nativeTools){
        $tk=Get-TsmWorkshopNativeKey $tool;if(-not $tk -or -not $tk.StartsWith($result.cam_document_id+'#')){continue}
        try{$creation=Get-TsmEditorCreationOperation $tool $Document $null;$ck=Get-TsmWorkshopNativeKey $creation;if($ck){$creationByTool[$tk]=$creation;if(-not $owners.ContainsKey($ck)){$owners[$ck]=@()};$owners[$ck]+=@($tk)}}catch{}
    }
    foreach($t in @($Evidence.tools)){
        $tk=[string]$t.native_key
        $a=@($Assets|Where-Object {$_.group -eq 'Tools' -and [string]$_.native_element_id -eq [string]$t.element_id -and [string]$_.source_document_id -eq [string]$t.source_document_id})
        $r=[ordered]@{native_key=$tk;tool_asset='';creation_key='';status='unresolved';detail='';occurrences=@();tool_occurrence=$null;holder_occurrence=$null;holder_asset=''}
        $result.tools+=@($r)
        if($a.Count -ne 1 -or -not $t.source_document_id){$r.detail='Source tool identity ambiguous or unavailable';continue};$r.tool_asset=$a[0].id
        if($t.role -eq 'magazine'){$r.status='stored';$r.detail='Magazine tool';continue}
        if(-not $creationByTool.ContainsKey($tk)){$r.detail='Native tool creation owner unavailable';continue}
        $creation=$creationByTool[$tk];$ck=Get-TsmWorkshopNativeKey $creation;$r.creation_key=$ck
        if(@($owners[$ck]).Count -ne 1){$r.detail='Creation contains multiple native tool instances';continue}
        $queue=New-Object System.Collections.Queue;$queue.Enqueue($creation);$seen=@{};$items=New-Object 'System.Collections.Generic.List[object]';$defs=@{};$partial=$false
        while($queue.Count -gt 0 -and $seen.Count -lt 512){
            $el=$queue.Dequeue();$ek=Get-TsmWorkshopNativeKey $el
            if(-not $ek -or -not $ek.StartsWith($result.cam_document_id+'#') -or $seen.ContainsKey($ek)){continue};$seen[$ek]=$true
            # Only the creation's own constituents are traversed. Never follow an arbitrary common machine ancestor.
            try{foreach($child in @($script:Elements.GetConstituents($el))){if($null -ne $child -and -not $child.IsEmpty){$queue.Enqueue($child)}}}catch{$partial=$true}
            try{$isCadOccurrence=($script:Assemblies.IsPartOccurrence($el) -or $script:Assemblies.IsAssemblyOccurrence($el))}catch{continue}
            if(-not $isCadOccurrence){continue}
            try{$definition=$script:Assemblies.GetOccurrenceDefinition($el);$dd=Get-TsmWorkshopRevision $definition;if(-not $dd){continue}}catch{$partial=$true;continue}
            $rec=[ordered]@{native_key=$ek;creation_key=$ck;source_document_id=$dd;name=(Safe-CamName $el);parent_key='';owner_key='';role='Unknown';definition_transform=$null;source_transform=$null;errors=@()}
            try{$rec.parent_key=Get-TsmWorkshopNativeKey ($script:Elements.GetParent($el))}catch{$rec.errors+=@('parent: '+$_.Exception.Message)}
            try{$rec.owner_key=Get-TsmWorkshopNativeKey ($script:Elements.GetOwner($el))}catch{$rec.errors+=@('owner: '+$_.Exception.Message)}
            try{$rec.definition_transform=Convert-TsmWorkshopTransform ($script:Geo.GetOccurrenceDefinitionTransform($el))}catch{$rec.errors+=@('definition transform: '+$_.Exception.Message)}
            try{$rec.source_transform=Convert-TsmWorkshopTransform ($script:Geo.GetOccurrenceSourceTransform($el))}catch{$rec.errors+=@('source transform: '+$_.Exception.Message)}
            if($dd -eq $t.source_document_id){$rec.role='ToolSource'}else{try{$rec.role=Get-DocumentComponentRoleFast $definition}catch{}}
            $items.Add($rec);$defs[$ek]=$definition
        }
        if($queue.Count -gt 0){$partial=$true};$r.occurrences=@($items.ToArray())
        if($partial){$r.detail='Creation traversal incomplete; no automatic composition';continue}
        $toolOccurrences=@($items|Where-Object {$_.role -eq 'ToolSource'})
        $holderOccurrences=@($items|Where-Object {$_.role -eq 'Holder'})
        if($toolOccurrences.Count -ne 1 -or $holderOccurrences.Count -ne 1){$r.detail=('Native occurrences: '+$toolOccurrences.Count+' source tool / '+$holderOccurrences.Count+' holder');continue}
        $to=$toolOccurrences[0];$ho=$holderOccurrences[0]
        # Do not use children already included in the exported source tool assembly.
        if(($ho.parent_key -eq $to.native_key) -or ($ho.owner_key -eq $to.native_key) -or -not $to.parent_key -or $to.parent_key -ne $ho.parent_key){$r.detail='Distinct sibling tool/holder occurrences not established';continue}
        if($null -eq $to.definition_transform -or $null -eq $ho.definition_transform){$r.detail='Native occurrence transformation unavailable';continue}
        if($Budget.Busy -or -not $Step){$r.detail='STEP export unavailable';continue}
        $dd=$ho.source_document_id
        if($exported.ContainsKey($dd)){$h=$exported[$dd]}else{
            $serial++;$hid='native-holder-{0:D3}' -f $serial
            $h=New-TsmWorkshopAsset -Id $hid -Group 'NativeHolders' -Label $ho.name -Scope 'Native creation-associated holder source; documentary composition only' -Document $defs[$ho.native_key] -Step $Step -Root $Root -Budget $Budget
            $h|Add-Member NoteProperty source_document_id $dd -Force
            if($h.step){$newAssets.Add($h);$exported[$dd]=$h}
        }
        if(-not $h.step){$r.detail='Holder source STEP failed';continue}
        $r.tool_occurrence=$to;$r.holder_occurrence=$ho;$r.holder_asset=$h.id;$r.status='native_sibling_candidate';$r.detail='Native sibling occurrence transforms; documentary preview, not machining certified'
    }
    return [pscustomobject]@{evidence=$result;assets=@($newAssets.ToArray())}
}
