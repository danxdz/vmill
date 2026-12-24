# Native setup identities only. No document edits, stock computation or name/size joins.
function ConvertFrom-TsmSetupElementReference {
    param([string]$Value,[string]$Revision)
    # A single colon points to a CAM owner/proxy, not an explicit shape.
    if($Value -cmatch '^(.+)::([0-9]+)$' -and $matches[1] -ceq $Revision){return ($Revision+'#'+$matches[2])}
    return ''
}
function Get-TsmWorkshopSetupEvidence {
    param($Document,[int]$MaxElements=5000,[int]$MaxConstituents=1000)
    $revision=Get-TsmWorkshopRevision $Document
    $out=[ordered]@{schema='tsm-native-setup/1';cam_document_id=$revision;status='read';parts=@();operations=@();role_shapes=@();auxiliaries=@();errors=@();geometry_binding='native_only_no_step_face_mapping'}
    $hostApi=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]
    $partApi=$hostApi::Parts;$parameterApi=$hostApi::Parameters;$operationApi=$hostApi::Operations
    $elements=@{};$types=@{};$setups=@();$visited=@{};$children=@{};$remaining=$MaxConstituents
    try{
        $all=@($script:Elements.GetElements($Document))
        if($all.Count -gt $MaxElements){$out.status='partial';$out.errors+=@('Native element scan limit reached')}
        foreach($e in ($all|Select-Object -First $MaxElements)){
            $key=Get-TsmWorkshopNativeKey $e;$type=$script:Elements.GetTypeFullName($e)
            $elements[$key]=$e;$types[$key]=$type
            if($type -match '\.(OldPartSettingOccurrenceEntity|PartSettingOccurrenceEntity)$'){$setups+=@($e)}
        }
        # Follow native setup constituents to include hidden stock/finish shapes.
        foreach($setup in $setups){
            $queue=New-Object 'System.Collections.Generic.Queue[object]';$queue.Enqueue($setup)
            $setupKey=Get-TsmWorkshopNativeKey $setup;$descendants=@();$visited=@{}
            while($queue.Count -and $remaining -gt 0){
                $e=$queue.Dequeue();$key=Get-TsmWorkshopNativeKey $e
                if($visited.ContainsKey($key)) {continue};$visited[$key]=$true;$remaining--
                $elements[$key]=$e;$types[$key]=$script:Elements.GetTypeFullName($e);$descendants+=@($key)
                foreach($c in @($script:Elements.GetConstituents($e))){$queue.Enqueue($c)}
            }
            $children[$setupKey]=$descendants
            if($queue.Count){$out.status='partial';$out.errors+=@('Native setup constituent scan limit reached')}
        }
        foreach($part in @($script:CamDocuments.GetParts($Document))){
            $p=[ordered]@{native_key=(Get-TsmWorkshopNativeKey $part);name=$script:Elements.GetName($part);type=$script:Elements.GetTypeFullName($part);creation_key='';creation_type='';setup_key='';parameters=@();finish_shape_key='';initial_stock_shapes=@();result_stock=[ordered]@{owner_reference='';geometry_status='not_exposed';shape_key=''};errors=@()}
            $parent=$script:Elements.GetParent($part)
            if(-not $parent.IsEmpty){$p.creation_key=Get-TsmWorkshopNativeKey $parent;$p.creation_type=$script:Elements.GetTypeFullName($parent)}
            foreach($id in @($partApi.GetParameters($part))){
                try{$p.parameters+=@([ordered]@{name=$parameterApi.GetFullName($id);localized_name=$parameterApi.GetLocalizedName($id);value=$parameterApi.ToInvariantStringValue($id)})}catch{$p.errors+=@($_.Exception.Message)}
            }
            $finish=@($p.parameters|Where-Object {$_.name -ceq '$TopSolid.Cam.NC.Kernel.DB.Entities.Part.PartFinish'})
            if($finish.Count -eq 1){
                $key=ConvertFrom-TsmSetupElementReference -Value $finish[0].value -Revision $revision
                if($key -and $types[$key] -eq 'TopSolid.Kernel.DB.D3.Shapes.ShapeEntity'){
                    $p.finish_shape_key=$key
                    $out.role_shapes+=@([ordered]@{native_key=$key;part_key=$p.native_key;role='design';evidence='CAM PartFinish explicit native shape reference'})
                    $owners=@($children.Keys|Where-Object {$children[$_] -contains $key})
                    if($owners.Count -eq 1){$p.setup_key=$owners[0]}
                }
            }
            if($p.setup_key){foreach($key in $children[$p.setup_key]){
                if($types[$key] -ne 'TopSolid.Cam.NC.Kernel.DB.PartSetting.Stock.StockOccurrenceEntity'){continue}
                foreach($shape in @($script:Elements.GetConstituents($elements[$key]))){
                    $shapeKey=Get-TsmWorkshopNativeKey $shape
                    if($script:Elements.GetTypeFullName($shape) -ne 'TopSolid.Kernel.DB.D3.Shapes.ShapeEntity'){continue}
                    $s=[ordered]@{native_key=$shapeKey;occurrence_key=$key;part_key=$p.native_key;setup_key=$p.setup_key;role='stock';category=[string]$script:Shapes.GetShapeCategoryType($shape);face_count=$script:Shapes.GetFaceCount($shape);evidence='Native StockOccurrenceEntity constituent in the PartFinish setup'}
                    $p.initial_stock_shapes+=@($s);$out.role_shapes+=@($s)
                }
            }}
            $stock=@($p.parameters|Where-Object {$_.name -ceq '$TopSolid.Cam.NC.Kernel.DB.Entities.Part.PartStock'})
            if($stock.Count -eq 1){$p.result_stock.owner_reference=[string]$stock[0].value}
            # Owner references are retained for diagnostics; never presented as result meshes.
            $out.parts+=@($p)
        }
        foreach($key in $types.Keys){if($types[$key] -eq 'TopSolid.Cad.Design.DB.AuxiliaryElements.AuxiliaryElementsOccurrenceEntity'){$out.auxiliaries+=@([ordered]@{native_key=$key;role='unclassified';reason='Auxiliary type alone does not establish a fixture role'})}}
        foreach($op in @($operationApi.GetOperations($Document))){
            try{
                $ex=[TopSolid.Cam.NC.Kernel.Automating.ElementExId]::new($op)
                $nc=$operationApi.GetNCOperation($ex);$part=$operationApi.GetPart($ex);$update=$operationApi.GetStockUpdateOperation($ex)
                $out.operations+=@([ordered]@{native_key=(Get-TsmWorkshopNativeKey $op);nc_operation_key=$(if(-not $nc.IsEmpty){Get-TsmWorkshopNativeKey $nc.ElementId}else{''});part_key=(Get-TsmWorkshopNativeKey $part);up_to_date=[bool]$operationApi.IsUpToDate($ex);stock_update_key=$(if(-not $update.IsEmpty){Get-TsmWorkshopNativeKey $update.ElementId}else{''});result_geometry_status='not_exposed'})
            }catch{$out.status='partial';$out.errors+=@('Operation '+(Get-TsmWorkshopNativeKey $op)+': '+$_.Exception.Message)}
        }
    }catch{$out.status='partial';$out.errors+=@($_.Exception.Message)}
    return [pscustomobject]$out
}
