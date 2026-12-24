# Portable, read-only Automation metadata. No add-in or external runtime.
function Get-TsmCamToolDocumentProperties {
    param([array]$ParameterRows)
    $result=[ordered]@{PartNumber='';ComplementaryPartNumber='';Manufacturer='';ManufacturerPartNumber='';Description='';Comment='';Evidence=@();Conflicts=@()}
    foreach($p in $ParameterRows){
        $full=[string]$p.FullName
        if($full -notmatch '^\$TopSolid\.Cam\.NC\.Kernel\.DB\.Tools\.Entities\.Tool\.(.+)$'){continue}
        $suffix=$matches[1]
        if($suffix -match '^Component'){continue}
        $suffix=$suffix -replace '^DefinitionDocument\.',''
        $field=switch -Regex (ConvertTo-TsmTurningNormalizedName $suffix){
            '^(manufacturer|fabricantoutil)$' {'Manufacturer'}
            '^(manufacturerpartnumber|numeropiecefabricantoutil)$' {'ManufacturerPartNumber'}
            '^(partnumber|numeropieceoutil|referenceoutil)$' {'PartNumber'}
            '^(complementarypartnumber|erppartnumber|numeropiececomplementaireoutil)$' {'ComplementaryPartNumber'}
            '^(description|descriptionoutil)$' {'Description'}
            '^comment$' {'Comment'}
        }
        if(-not $field){continue}
        $value=[string]$p.DisplayValue
        if(-not $value){continue}
        $result.Evidence+=@([pscustomobject]@{Field=$field;FullName=$full;Value=$value})
        if($result[$field] -and $result[$field] -ne $value){$result.Conflicts+=@($field)}else{$result[$field]=$value}
    }
    foreach($field in $result.Conflicts){$result[$field]=''}
    return [pscustomobject]$result
}

function Get-TsmPdmToolProperties {
    param($Pdm)
    $values=[ordered]@{PdmId='';Name='';PartNumber='';ComplementaryPartNumber='';Manufacturer='';ManufacturerPartNumber='';Description='';Comment='';ReadErrors=@()}
    if(-not (Test-IsPdmObjectId $Pdm) -or $Pdm.IsEmpty){$values.ReadErrors=@('Invalid or empty native PDM identity');return [pscustomobject]$values}
    $values.PdmId=[string]$Pdm.Id
    foreach($field in @('Name','PartNumber','ComplementaryPartNumber','Manufacturer','ManufacturerPartNumber','Description','Comment')){
        $method='Get'+$field
        try{$values[$field]=[string]$script:Pdm.$method($Pdm)}catch{$values.ReadErrors+=@($method+': '+$_.Exception.Message)}
    }
    return [pscustomobject]$values
}

function Get-TsmDocumentToolAnalysis {
    param($Row)
    $geometry=[ordered]@{}
    foreach($name in @('CuttingDiameterMm','CuttingLengthMm','CornerRadiusMm','Teeth','FluteLengthMm','ShankDiameterMm','DepthDrillingMm','OverallLengthMm','ShankMinimalDistanceMm','ShankInitialDistanceMm','ShankMaximalDistanceMm','ToolingSystem','ToolingSystemSizeMm','CenterCutting','LeftHand')){
        $geometry[$name]=Get-TsmProperty $Row $name
    }
    return [pscustomobject]@{
        Role=[string]$Row.Role;ToolType=[string]$Row.ToolType;ToolTypeSource=[string]$Row.ToolTypeSource
        Geometry=[pscustomobject]$geometry;Functions=[string]$Row.FullFunctionText;Parameters=[string]$Row.FullParameterText
        PublishedValues=(Get-TsmProperty $Row 'AllValues');AnalyzeError=[string]$Row.AnalyzeError
    }
}

function Get-TsmToolAssemblyComponents {
    param($Pdm,[int]$Limit=128,[int]$MaxDepth=8)
    $result=[ordered]@{Components=@();Warnings=@();Complete=$true}
    if($null -eq $script:Assemblies){$result.Complete=$false;$result.Warnings=@('CAD Design assembly service unavailable');return [pscustomobject]$result}
    $queue=New-Object System.Collections.Queue
    $queue.Enqueue(@{Pdm=$Pdm;Depth=0;Ancestors=@();Path='root'})
    # Shared for one CAM inspection: holders/inserts reused by several tools are read once.
    if($null -eq $script:TsmComponentCache){$script:TsmComponentCache=@{}}
    $cache=$script:TsmComponentCache;$visited=0
    while($queue.Count){
        $node=$queue.Dequeue();$key=[string]$node.Pdm.Id
        if($node.Ancestors -contains $key){$result.Complete=$false;$result.Warnings+=@('Cyclic component reference: '+$node.Path);continue}
        try{
            $doc=$script:Documents.GetDocument($node.Pdm)
            if($null -eq $doc -or $doc.IsEmpty){throw 'Source document unavailable'}
            if(-not $script:Assemblies.IsAssembly($doc)){continue}
            $parts=@($script:Assemblies.GetParts($doc))
            if($node.Depth -ge $MaxDepth -and $parts.Count){$result.Complete=$false;$result.Warnings+=@('Component depth limit: '+$node.Path);continue}
            foreach($occ in $parts){
                if(++$visited -gt $Limit){$result.Complete=$false;$result.Warnings+=@('Component occurrence limit reached: '+$Limit);$queue.Clear();break}
                $path=$node.Path+'/'+[string]$occ.Id
                try{
                    $definition=$script:Assemblies.GetOccurrenceDefinition($occ)
                    if($null -eq $definition -or $definition.IsEmpty){throw 'Empty occurrence definition'}
                    $childPdm=$script:Documents.GetPdmObject($definition)
                    if(-not (Test-IsPdmObjectId $childPdm) -or $childPdm.IsEmpty){throw 'Invalid component PDM identity'}
                    $childKey=[string]$childPdm.Id
                    if(-not $cache.ContainsKey($childKey)){
                        $properties=Get-TsmPdmToolProperties $childPdm
                        $row=New-DocumentRow $childPdm '<tool component>'
                        if($row){
                            try{Analyze-DocumentRow $row}catch{$row.AnalyzeError=$_.Exception.Message}
                        }
                        $cache[$childKey]=@{Properties=$properties;Row=$row}
                    }
                    $cached=$cache[$childKey];$r=$cached.Row
                    if(-not $r -or $cached.Properties.ReadErrors.Count -or $r.AnalyzeError){$result.Complete=$false}
                    $result.Components+=@([pscustomobject]@{
                        Path=$path;ParentPdmId=$key;OccurrenceId=[string]$occ.Id;Depth=$node.Depth+1
                        SourceDocumentId=[string]$definition.PdmDocumentId;Properties=$cached.Properties
                        Role=[string]$r.Role;ToolType=[string]$r.ToolType;Functions=[string]$r.FullFunctionText
                        Parameters=[string]$r.FullParameterText;AnalyzeError=[string]$r.AnalyzeError
                        Analysis=(Get-TsmDocumentToolAnalysis $r)
                    })
                    $queue.Enqueue(@{Pdm=$childPdm;Depth=$node.Depth+1;Ancestors=@($node.Ancestors)+@($key);Path=$path})
                }catch{$result.Complete=$false;$result.Warnings+=@($path+': '+$_.Exception.Message)}
            }
        }catch{$result.Complete=$false;$result.Warnings+=@($node.Path+': '+$_.Exception.Message)}
    }
    return [pscustomobject]$result
}

function ConvertTo-TsmAssemblyComponentText {
    param($Evidence)
    $lines=New-Object System.Collections.Generic.List[string]
    foreach($c in @($Evidence.Components)){
        $p=$c.Properties
        $lines.Add('COMPONENT: '+$p.Name+' | PDM '+$p.PdmId+' | '+$c.Path)
        $role=if($c.Role -eq 'Holder / Mounting'){'Holder'}elseif($c.Role -eq 'Complete Tool'){'Assembly'}else{$c.Role}
        $lines.Add('COMPONENT ROLE: '+$role)
        foreach($pair in @(@('PartNumber','PART NUMBER'),@('Manufacturer','MANUFACTURER'),@('ManufacturerPartNumber','MANUFACTURER PN'),@('ComplementaryPartNumber','COMPLEMENTARY PN'),@('Description','DESCRIPTION'),@('Comment','COMMENT'))){
            if($p.($pair[0])){$lines.Add('COMPONENT '+$pair[1]+': '+$p.($pair[0]))}
        }
        if($c.Functions){$lines.Add($c.Functions)}
        if($c.Parameters){$lines.Add('DOCUMENT PARAMETERS'+[Environment]::NewLine+$c.Parameters)}
    }
    return ($lines.ToArray() -join [Environment]::NewLine)
}
