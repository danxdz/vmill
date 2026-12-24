# Custom CAM Excel templates. PowerShell 5.1 + built-in .NET OOXML (no Excel/COM).
# A row containing {{tool.*}} / {{operation.*}} is one preformatted slot.
# Unused slots are hidden. Copy template rows in Excel to increase capacity.
# This changes a COPY of the .xlsx and never alters the user-selected template.

function Get-TsmTemplateEntryText {
    param($Zip,[string]$Name)
    $entry = $Zip.GetEntry($Name)
    if ($null -eq $entry) { return $null }
    $stream = $entry.Open()
    $reader = [IO.StreamReader]::new($stream,[Text.Encoding]::UTF8,$true)
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}
function Set-TsmTemplateEntryText {
    param($Zip,[string]$Name,[string]$Contents)
    $existing = $Zip.GetEntry($Name)
    if ($null -ne $existing) { $existing.Delete() }
    $entry = $Zip.CreateEntry($Name,[IO.Compression.CompressionLevel]::Optimal)
    $stream = $entry.Open()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Contents)
        $stream.Write($bytes,0,$bytes.Length)
    } finally { $stream.Dispose() }
}
function Get-TsmTemplateXml {
    param($Zip,[string]$Name)
    $text = Get-TsmTemplateEntryText $Zip $Name
    if ($null -eq $text) { return $null }
    $doc = New-Object Xml.XmlDocument
    $doc.PreserveWhitespace = $true
    $doc.XmlResolver = $null
    $doc.LoadXml($text)
    return $doc
}
function Set-TsmTemplateXml {
    param($Zip,[string]$Name,$Document)
    Set-TsmTemplateEntryText $Zip $Name $Document.OuterXml
}
function Get-TsmTemplateCellText {
    param($Cell,[array]$Shared,[string]$NS)
    $t = [string]$Cell.GetAttribute('t')
    if ($t -eq 's') {
        $v = $Cell.GetElementsByTagName('v',$NS) | Select-Object -First 1
        if ($null -eq $v) { return '' }
        $idx = 0
        if (-not [int]::TryParse([string]$v.InnerText,[ref]$idx)) { return '' }
        if ($idx -lt 0 -or $idx -ge $Shared.Count) { return '' }
        return [string]$Shared[$idx]
    }
    if ($t -eq 'inlineStr') {
        $nodes = @($Cell.GetElementsByTagName('t',$NS))
        return ($nodes | ForEach-Object { [string]$_.InnerText }) -join ''
    }
    $value = $Cell.GetElementsByTagName('v',$NS) | Select-Object -First 1
    if ($null -eq $value) { return '' }
    return [string]$value.InnerText
}
function Set-TsmTemplateCell {
    param($Cell,$Value,[string]$NS)
    # Do not change formatting, only the cell payload.
    foreach ($child in @($Cell.ChildNodes)) { [void]$Cell.RemoveChild($child) }
    if ($null -ne $Value -and ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal])) {
        $n = [double]$Value
        if (-not ([double]::IsNaN($n) -or [double]::IsInfinity($n))) {
            $Cell.SetAttribute('t','n')
            $v = $Cell.OwnerDocument.CreateElement('v',$NS)
            $v.InnerText = $n.ToString('R',[Globalization.CultureInfo]::InvariantCulture)
            [void]$Cell.AppendChild($v)
            return
        }
    }
    $Cell.SetAttribute('t','inlineStr')
    $is = $Cell.OwnerDocument.CreateElement('is',$NS)
    $t = $Cell.OwnerDocument.CreateElement('t',$NS)
    # Use the reserved XML prefix explicitly: .NET may otherwise serialize an invalid
    # xmlns:dNN declaration for the reserved XML namespace (Excel repair prompt).
    $xmlSpace = $Cell.OwnerDocument.CreateAttribute('xml','space','http://www.w3.org/XML/1998/namespace')
    $xmlSpace.Value = 'preserve'
    [void]$t.Attributes.Append($xmlSpace)
    $t.InnerText = if ($null -eq $Value) { '' } else { [string]$Value }
    [void]$is.AppendChild($t)
    [void]$Cell.AppendChild($is)
}
function New-TsmTemplateMaps {
    param($Data,[array]$ToolRows,[array]$OperationRows)
    $first = @($Data.Documents | Where-Object { $null -ne $_ } | Select-Object -First 1)
    $camNames = @($Data.Documents | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.Name } | Where-Object { $_ })
    $meta = @{
        'project.name'=[string]$Data.Project
        'project.machine'=(@($Data.Machines) | Where-Object { $_ } | Select-Object -Unique) -join ', '
        'project.cam'=($camNames -join ', ')
        'project.parts'=(@($Data.Parts) | Where-Object { $_ } | Select-Object -Unique) -join ', '
        'project.generated_at'=(Get-Date).ToString('yyyy-MM-dd HH:mm')
        'project.tool_count'=$ToolRows.Count
        'project.operation_count'=$OperationRows.Count
    }
    return $meta
}
function Format-TsmTemplateMeasure {
    param($Value,[string]$Unit)
    if ($null -eq $Value -or [string]$Value -eq '') { return '' }
    $text = ([string]$Value).Trim()
    # TopSolid may already include the requested unit (for example 0,8 mm).
    # Strip it only on an exact, unit-matched numeric value, never on formulas.
    if($Unit -eq 'mm' -and $text -match '^([-+]?(?:\d+(?:[.,]\d+)?|[.,]\d+))\s*mm$'){$text=$matches[1]}
    elseif($Unit -eq '°' -and $text -match '^([-+]?(?:\d+(?:[.,]\d+)?|[.,]\d+))\s*°$'){$text=$matches[1]}
    # Accept only standalone numeric measurements. No guessed dimensions or units.
    if ($text -notmatch '^[-+]?(?:\d+(?:[.,]\d+)?|[.,]\d+)$') {
        return ('A verifier (source : ' + $text + ')')
    }
    $num = 0.0
    if (-not [double]::TryParse($text.Replace(',','.'),
        [Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$num)) {
        return ('A verifier (source : ' + $text + ')')
    }
    if ([double]::IsNaN($num) -or [double]::IsInfinity($num)) { return 'Valeur invalide' }
    return $num.ToString('0.######',[Globalization.CultureInfo]::GetCultureInfo('fr-FR')) + ' ' + $Unit
}
function Get-TsmTemplateDetail {
    param($Row,[ValidateSet('identity','cutting','geometry','reference','operations')][string]$Kind)
    $lines=New-Object System.Collections.Generic.List[string]
    if ($Kind -eq 'identity') {
        $type=[string](Get-TsmProperty $Row 'Type')
        $role=[string](Get-TsmProperty $Row 'Role')
        $holder=[string](Get-TsmProperty $Row 'HolderName')
        if ($type) { [void]$lines.Add('Type : '+$type) }
        if ($role) { [void]$lines.Add('Fonction : '+$role) }
        if ($holder) { [void]$lines.Add('Porte-outil : '+$holder) }
    }
    elseif ($Kind -eq 'cutting') {
        foreach ($item in @(
            @('Lc', 'LongueurCoupeMm', 'mm'),
            @('Lg', 'LongueurGoujureMm', 'mm'),
            @('Prof. perçage', 'ProfondeurPercageMm', 'mm')
        )) {
            $formatted=Format-TsmTemplateMeasure (Get-TsmProperty $Row $item[1]) $item[2]
            if ($formatted) { [void]$lines.Add(($item[0]+ ' : ' + $formatted)) }
        }
    }
    elseif ($Kind -eq 'geometry') {
        foreach ($item in @(
            @('Ø', 'DiametreMm', 'mm'),
            @('R', 'RayonMm', 'mm'),
            @('Queue Ø', 'QueueMm', 'mm'),
            @('Pointe', 'AnglePointeDeg', '°')
        )) {
            $formatted=Format-TsmTemplateMeasure (Get-TsmProperty $Row $item[1]) $item[2]
            if ($formatted) { [void]$lines.Add(($item[0]+' : '+$formatted)) }
        }
        $turningDetails=[string](Get-TsmProperty $Row 'DetailsTournage')
        if($turningDetails){
            [void]$lines.Add('TOURNAGE (TopSolid)')
            foreach($detail in @($turningDetails -split '\r?\n')) { if($detail){[void]$lines.Add($detail)} }
        }
        $teeth=[string](Get-TsmProperty $Row 'Dents')
        if ($teeth) { [void]$lines.Add('Z : '+$teeth) }
    }
    elseif ($Kind -eq 'reference') {
        $manufacturer=[string](Get-TsmProperty $Row 'Fabricant')
        $mfrRef=[string](Get-TsmProperty $Row 'ReferenceFabricant')
        $ref=[string](Get-TsmProperty $Row 'Reference')
        if ($manufacturer) { [void]$lines.Add('Fab. outil : '+$manufacturer) }
        # Do not conflate assembly manufacturer with an insert/holder supplier.
        $component=''
        foreach($line in (([string](Get-TsmProperty $Row 'TexteComposants')) -split '\r?\n')){
            if($line -match '^COMPONENT:\s*(.+)$'){$component=$matches[1].Trim();continue}
            if($component -and $line -match '^COMPONENT (MANUFACTURER|MANUFACTURER PN):\s*(.*)$'){
                $label=if($matches[1] -eq 'MANUFACTURER'){'Fab.'}else{'Réf. fab.'}
                [void]$lines.Add(($component+': '+$label+' '+$matches[2].Trim()))
            }
        }
        if ($mfrRef) { [void]$lines.Add('Réf. fab. : '+$mfrRef) }
        elseif ($ref) { [void]$lines.Add('Réf. : '+$ref) }
    }
    elseif ($Kind -eq 'operations') {
        $count=Get-TsmProperty $Row 'NombreOperations'
        if ($null -ne $count -and [string]$count -ne '') { [void]$lines.Add(([string]$count)+' opération(s)') }
        $labels=[string](Get-TsmProperty $Row 'OperationsLiees')
        if ($labels) {
            foreach ($part in @($labels -split '\s+\|\s+')) {
                if ($part.Trim()) { [void]$lines.Add($part.Trim()) }
            }
        }
    }
    if ($lines.Count -eq 0 -and $Kind -in @('cutting','geometry','reference')) { return 'Non renseigné' }
    return ($lines.ToArray() -join "`n")
}

# Short workshop summaries. Keep full raw information in the standard technical report.
# In the workshop sheet a tool is one row: do not list every CAM operation here.
function Get-TsmWorkshopGeometry {
    param($Row)
    $out=New-Object System.Collections.Generic.List[string]
    $type=[string](Get-TsmProperty $Row 'Type')
    # CornerRadius can be published by MILLING tools as well: nose-radius
    # presence alone is not a reliable turning classification.
    $hasInsert=([string](Get-TsmProperty $Row 'Plaquette') -ne '')
    $isMilling=($type -match '(?i)frais|mill|foret|drill|ream|al[eé]soir|chanfrein')
    $turning=(-not $isMilling -and ($type -match '(?i)tourn|turning|gorg|groov|filet|thread|tron[cç]onn' -or $hasInsert))
    if($turning){
        $r=Format-TsmTemplateMeasure (Get-TsmProperty $Row 'RayonBec') 'mm'
        if($r -and $r -notlike 'A verifier*'){[void]$out.Add('R bec : '+$r)}
        $orient=[string](Get-TsmProperty $Row 'Orientation')
        if($orient){[void]$out.Add('Orientation : '+$orient)}
        $projection=Format-TsmTemplateMeasure (Get-TsmProperty $Row 'Sortie') 'mm'
        if($projection -and $projection -notlike 'A verifier*' -and $projection -ne '0 mm'){[void]$out.Add('Sortie : '+$projection)}
        $angle=Format-TsmTemplateMeasure (Get-TsmProperty $Row 'AngleAttaque') '°'
        if($angle -and $angle -notlike 'A verifier*' -and $angle -ne '0 °' -and $out.Count -lt 3){[void]$out.Add('Angle : '+$angle)}
    } else {
        $d=Format-TsmTemplateMeasure (Get-TsmProperty $Row 'DiametreMm') 'mm'
        if($d -and $d -notlike 'A verifier*'){
            $source=[string](Get-TsmProperty $Row 'DiametreSource')
            $tag=if($source -eq 'CAM lie'){'Ø CAM : '}else{'Ø : '}
            [void]$out.Add($tag+$d)
        }
        $lc=Format-TsmTemplateMeasure (Get-TsmProperty $Row 'LongueurCoupeMm') 'mm'
        if($lc -and $lc -notlike 'A verifier*'){[void]$out.Add('Lc : '+$lc)}
        $z=Get-TsmProperty $Row 'Dents'
        if($null -ne $z -and [string]$z -match '^\d+$'){[void]$out.Add('Z : '+[string]$z)}
        $shank=Format-TsmTemplateMeasure (Get-TsmProperty $Row 'QueueMm') 'mm'
        if($shank -and $shank -notlike 'A verifier*' -and $out.Count -lt 3){[void]$out.Add('Ø queue : '+$shank)}
    }
    if($out.Count -eq 0){return '—'}
    return ($out.ToArray() -join "`n")
}
function Get-TsmWorkshopAssembly {
    param($Row)
    $out=New-Object System.Collections.Generic.List[string]
    $insert=[string](Get-TsmProperty $Row 'Plaquette')
    $holder=[string](Get-TsmProperty $Row 'PorteOutil')
    # In the compact workshop layout, the next column already contains the
    # insert's manufacturer and verified part number. Avoid displaying the
    # same insert twice, but keep its name here if no component supplier
    # information exists (e.g. an older generic PDM assembly).
    $hasInsertReference=$false
    $currentRole=''
    foreach($line in (([string](Get-TsmProperty $Row 'TexteComposants')) -split '\r?\n')){
        if($line -match '^COMPONENT:'){$currentRole='';continue}
        if($line -match '^COMPONENT ROLE:\s*(.+)$'){$currentRole=$matches[1].Trim();continue}
        if($currentRole -eq 'Insert' -and $line -match '^COMPONENT MANUFACTURER PN:\s*(\S.*)$'){
            $hasInsertReference=$true
        }
    }
    if($insert -and -not $hasInsertReference){[void]$out.Add('Plaquette : '+$insert)}
    if($holder){
        $isBody=([string](Get-TsmProperty $Row 'TexteComposants') -match 'COMPONENT ROLE: Body')
        $label=if($isBody){'Corps : '}else{'Porte-outil : '}
        [void]$out.Add($label+$holder)
    }
    # The actual adapter/support is a third part, distinct from the tool body
    # and the machine 'Tourelle'. Show its name only when explicitly identified.
    $supportName='';$segmentName=''
    foreach($line in (([string](Get-TsmProperty $Row 'TexteComposants')) -split '\r?\n')){
        if($line -match '^COMPONENT:\s*(.+?)\s*\| CAM ToolHolder'){$segmentName=$matches[1].Trim();continue}
        if($segmentName -and $line -match '^COMPONENT ROLE:\s*Holder$'){$supportName=$segmentName;break}
    }
    if($supportName){[void]$out.Add('Support : '+$supportName)}
    if($out.Count -eq 0){return '—'}
    return ($out.ToArray() -join "`n")
}
function Get-TsmWorkshopReference {
    param($Row)
    $out=New-Object System.Collections.Generic.List[string]
    $raw=[string](Get-TsmProperty $Row 'TexteComposants')
    $components=New-Object System.Collections.ArrayList
    $current=$null
    foreach($line in ($raw -split '\r?\n')){
        if($line -match '^COMPONENT:\s*(.+?)(?:\s*\| CAM .*)?$'){
            $current=[pscustomobject]@{Name=$matches[1].Trim();Role='';Manufacturer='';ManufacturerPartNumber='';PartNumber='';ComplementaryPartNumber=''}
            [void]$components.Add($current)
        }elseif($null -ne $current -and $line -match '^COMPONENT ROLE:\s*(.+)$'){$current.Role=$matches[1].Trim()}
        elseif($null -ne $current -and $line -match '^COMPONENT MANUFACTURER:\s*(.+)$'){$current.Manufacturer=$matches[1].Trim()}
        elseif($null -ne $current -and $line -match '^COMPONENT MANUFACTURER PN:\s*(.+)$'){$current.ManufacturerPartNumber=$matches[1].Trim()}
        elseif($null -ne $current -and $line -match '^COMPONENT PART NUMBER:\s*(.+)$'){$current.PartNumber=$matches[1].Trim()}
        elseif($null -ne $current -and $line -match '^COMPONENT COMPLEMENTARY PN:\s*(.+)$'){$current.ComplementaryPartNumber=$matches[1].Trim()}
    }
    # A turning assembly has several independent suppliers. Never replace a
    # manufacturer part number with the concatenated top-level assembly label.
    foreach($role in @('Insert','Body','Cutter','Holder','Adapter','Assembly','Functional Component','Geometry / Other','Other','')){
        $entries=@($components | Where-Object { $_.Role -eq $role -and ($_.Manufacturer -or $_.ManufacturerPartNumber -or $_.PartNumber -or $_.ComplementaryPartNumber) })
        if($entries.Count -eq 0){continue}
        foreach($c in $entries){
        $label=switch($role){'Insert' {'Plaquette'} 'Body' {'Corps'} 'Cutter' {'Outil coupant'} 'Holder' {'Support'} 'Adapter' {'Adaptateur'} 'Assembly' {'Ensemble'} default {'Composant'}}
        if($entries.Count -gt 1){$label+=' '+$c.Name}
        # Explicitly remove an empty first member from the joined fields.
        $details=@([string]$c.Manufacturer,[string]$c.ManufacturerPartNumber) | Where-Object { $_ }
        if($role -eq 'Holder' -and [string]$c.ManufacturerPartNumber -match '^\d{1,2}$'){
            $details=@([string]$c.Manufacturer,('réf. brute '+[string]$c.ManufacturerPartNumber+' (à vérifier)')) | Where-Object { $_ }
        }
        if($c.PartNumber){$details+=@('réf. PDM '+$c.PartNumber)}
        if($c.ComplementaryPartNumber){$details+=@('réf. complémentaire '+$c.ComplementaryPartNumber)}
        [void]$out.Add($label+' : '+($details -join ' / '))
        }
    }
    if($out.Count -gt 0){return ($out.ToArray() -join "`n")}
    $manufacturer=[string](Get-TsmProperty $Row 'Fabricant')
    $mfrRef=[string](Get-TsmProperty $Row 'ReferenceFabricant')
    $part=[string](Get-TsmProperty $Row 'Reference')
    if($manufacturer){[void]$out.Add($manufacturer)}
    if($mfrRef){[void]$out.Add('Réf. fab. : '+$mfrRef)}
    elseif($part){[void]$out.Add('Réf. : '+$part)}
    $complementary=[string](Get-TsmProperty $Row 'ReferenceComplementaire')
    if($complementary){[void]$out.Add('Réf. complémentaire : '+$complementary)}
    if($out.Count -eq 0){return '—'}
    return ($out.ToArray() -join "`n")
}
function Get-TsmToolTemplateMap {
    param($Row)
    $reference = [string](Get-TsmProperty $Row 'ReferenceFabricant')
    if (-not $reference) { $reference = [string](Get-TsmProperty $Row 'Reference') }
    # 'OutilMonte' is a mounted ASSEMBLY, not a separately verified holder.
    $holder = [string](Get-TsmProperty $Row 'HolderName')
    $t = [string](Get-TsmProperty $Row 'T')
    if($t -match '^[0-9]+$'){$t='T'+$t}
    return @{
        'tool.t'=$t; 'tool.number'=$t
        'tool.name'=(Get-TsmProperty $Row 'Outil'); 'tool.assembly'=(Get-TsmProperty $Row 'OutilMonte')
        'tool.holder'=$holder; 'tool.reference'=$reference
        'tool.length_mm'=(Get-TsmProperty $Row 'LongueurCoupeMm')
        'tool.diameter_mm'=(Get-TsmProperty $Row 'DiametreMm')
        'tool.radius_mm'=(Get-TsmProperty $Row 'RayonMm')
        'tool.operation_count'=(Get-TsmProperty $Row 'NombreOperations')
        'tool.operations'=(Get-TsmProperty $Row 'OperationsLiees')
        'tool.turning'=(Get-TsmProperty $Row 'DetailsTournage')
        'tool.insert'=(Get-TsmProperty $Row 'Plaquette')
        'tool.holder_reference'=(Get-TsmProperty $Row 'PorteOutil')
        'tool.nose_radius'=(Get-TsmProperty $Row 'RayonBec')
        'tool.approach_angle'=(Get-TsmProperty $Row 'AngleAttaque')
        'tool.clearance_angle'=(Get-TsmProperty $Row 'AngleDepouille')
        'tool.orientation'=(Get-TsmProperty $Row 'Orientation')
        'tool.type'=(Get-TsmProperty $Row 'Type')
        'tool.role'=(Get-TsmProperty $Row 'Role')
        'tool.teeth'=(Get-TsmProperty $Row 'Dents')
        'tool.shank_mm'=(Get-TsmProperty $Row 'QueueMm')
        'tool.flute_mm'=(Get-TsmProperty $Row 'LongueurGoujureMm')
        'tool.drilling_depth_mm'=(Get-TsmProperty $Row 'ProfondeurPercageMm')
        'tool.tip_angle_deg'=(Get-TsmProperty $Row 'AnglePointeDeg')
        'tool.tooling_system'=(Get-TsmProperty $Row 'Systeme')
        'tool.coolant_internal'=(Get-TsmProperty $Row 'ArrosageInterne')
        'tool.workshop_geometry'=(Get-TsmWorkshopGeometry $Row)
        'tool.workshop_assembly'=(Get-TsmWorkshopAssembly $Row)
        'tool.workshop_reference'=(Get-TsmWorkshopReference $Row)
        'tool.diameter_source'=(Get-TsmProperty $Row 'DiametreSource')
        'tool.detail_identity'=(Get-TsmTemplateDetail $Row 'identity')
        'tool.detail_cutting'=(Get-TsmTemplateDetail $Row 'cutting')
        'tool.detail_geometry'=(Get-TsmTemplateDetail $Row 'geometry')
        'tool.detail_reference'=(Get-TsmTemplateDetail $Row 'reference')
        'tool.detail_operations'=(Get-TsmTemplateDetail $Row 'operations')
        'tool.manufacturer'=(Get-TsmProperty $Row 'Fabricant')
        'tool.pdm_id'=(Get-TsmProperty $Row 'PdmId'); 'tool.image'=''
    }
}
function Get-TsmOperationCuttingSummary {
    param($Row)
    $bits=New-Object System.Collections.Generic.List[string]
    foreach($part in @(@('VcMMin','Vc','m/min'),@('RPM','S','tr/min'),@('VfMmMin','Vf','mm/min'),@('FMmRev','F','mm/tr'),@('FzMm','fz','mm/dent'))){
        $value=Get-TsmProperty $Row ([string]$part[0])
        if($null -ne $value -and [string]$value -ne ''){
            [void]$bits.Add(([string]$part[1]+': '+[string]$value+' '+[string]$part[2]))
        }
    }
    return ($bits -join [Environment]::NewLine)
}
function Get-TsmWorkshopOperationName {
    param($Row)
    $text=[string](Get-TsmProperty $Row 'Description')
    if(-not $text){$text=[string](Get-TsmProperty $Row 'Operation')}
    $text=([regex]::Replace($text,'\s+',' ')).Trim()
    if($text.Length -gt 72){return $text.Substring(0,69)+'…'}
    return $text
}
function Get-TsmWorkshopYesNo {
    param($Value)
    if($null -eq $Value){return ''}
    $raw=([string]$Value).Trim()
    if($raw -match '^(?i:true|vrai|oui)$'){return 'Oui'}
    if($raw -match '^(?i:false|faux|non)$'){return 'Non'}
    return $raw
}
# Distinct labelled dimensions in the compact workshop columns.
function Get-TsmWorkshopOperationDimension {
    param($Row,[switch]$Correction)
    $type=[string](Get-TsmProperty $Row 'TypeOutil')
    $turning=(Test-TsmTurningDimensionType $type)
    $radius=if($Correction){Get-TsmProperty $Row 'RayonCorrection'}else{Get-TsmProperty $Row 'RayonBec'}
    $diameter=if($Correction){Get-TsmProperty $Row 'DiametreCorrection'}else{Get-TsmProperty $Row 'DiametreMm'}
    if($turning -and $null -ne $radius){$raw=[string]$radius;$prefix='R'}
    elseif(-not $turning -and $null -ne $diameter){$raw=[string]$diameter;$prefix='Ø'}
    else{return ''}
    if($raw -notmatch '^\s*=?\s*([0-9]+(?:[.,][0-9]+)?|[.,][0-9]+)\s*(?:mm)?\s*$'){return ''}
    $n=0.0
    if(-not [double]::TryParse($matches[1].Replace(',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n)){return ''}
    if($n -lt 0 -or ($prefix -eq 'Ø' -and -not $Correction -and $n -eq 0)){return ''}
    # Diameter is a real Excel numeric cell. Radius retains R in this mixed column.
    if($prefix -eq 'R'){return ('R'+$n.ToString('0.######',[Globalization.CultureInfo]::GetCultureInfo('fr-FR')))}
    return [double]$n
}
function Get-TsmOperationTemplateMap {
    param($Row)
    $t=[string](Get-TsmProperty $Row 'T')
    if($t -match '^[0-9]+$'){$t='T'+$t}
    return @{
        'operation.order'=(Get-TsmProperty $Row 'OrdreExport')
        'operation.name'=(Get-TsmProperty $Row 'Operation')
        'operation.description'=(Get-TsmProperty $Row 'Description')
        'operation.workshop_name'=(Get-TsmWorkshopOperationName $Row)
        'operation.program'=(Get-TsmProperty $Row 'Programme')
        'operation.phase'=(Get-TsmProperty $Row 'Phase')
        'operation.wcs'=(Get-TsmProperty $Row 'WCS')
        'operation.t'=$t
        'operation.tool'=(Get-TsmProperty $Row 'Outil')
        'operation.nose_radius'=(Get-TsmProperty $Row 'RayonBec')
        'operation.diameter_mm'=(Get-TsmProperty $Row 'DiametreMm')
        'operation.hole_diameter_mm'=(Get-TsmProperty $Row 'DiametreTrouMm')
        'operation.hole_depth_mm'=(Get-TsmProperty $Row 'ProfondeurTrouMm')
        'operation.compensation_radius'=(Get-TsmProperty $Row 'RayonCorrection')
        'operation.tool_dimension'=(Get-TsmWorkshopOperationDimension $Row)
        'operation.correction_dimension'=(Get-TsmWorkshopOperationDimension $Row -Correction)
        'operation.image'=''
        'operation.vc_m_min'=(Get-TsmProperty $Row 'VcMMin')
        'operation.vf_mm_min'=(Get-TsmProperty $Row 'VfMmMin')
        'operation.rpm'=(Get-TsmProperty $Row 'RPM')
        'operation.f_mm_rev'=(Get-TsmProperty $Row 'FMmRev')
        'operation.fz_mm'=(Get-TsmProperty $Row 'FzMm')
        'operation.ap_mm'=(Get-TsmProperty $Row 'ApMm')
        'operation.ae_mm'=(Get-TsmProperty $Row 'AeMm')
        'operation.coolant'=(Get-TsmProperty $Row 'Arrosage')
        'operation.tool_match'=(Get-TsmProperty $Row 'LiaisonOutil')
        'operation.direction'=(Get-TsmProperty $Row 'SensUsinage')
        'operation.compensation_method'=(Get-TsmProperty $Row 'MethodeCompensation')
        'operation.compensation_diameter'=(Get-TsmProperty $Row 'DiametreCorrection')
        'operation.compensation_code'=(Get-TsmProperty $Row 'CodeCompensation')
        'operation.compensation_code_label'=(Get-TsmWorkshopYesNo (Get-TsmProperty $Row 'CodeCompensation'))
        'operation.without_fillet'=(Get-TsmProperty $Row 'TrajectoireSansRaccord')
        'operation.technology_sources'=(Get-TsmProperty $Row 'TechnologieSources')
        'operation.cutting_summary'=(Get-TsmOperationCuttingSummary $Row)
    }
}
function Get-TsmTemplateColumnIndex {
    param([string]$CellRef)
    if ($CellRef -notmatch '^([A-Za-z]+)(\d+)$') { throw "Invalid template image cell: $CellRef" }
    $col = 0
    foreach ($letter in $matches[1].ToUpperInvariant().ToCharArray()) { $col = 26*$col + ([int][char]$letter - 64) }
    return ($col-1)
}
function Get-TsmTemplateSafePicture {
    param([string]$Relative,[string]$ImageRoot)
    if ($Relative -notmatch '^thumbs/tool-[0-9]{3,6}\.png$') { return $null }
    $full = Join-Path $ImageRoot ($Relative -replace '/',[IO.Path]::DirectorySeparatorChar)
    if ($null -eq (Get-TsmPngPixelDimensions $full)) { return $null }
    return $full
}
function Set-TsmTemplateSheetPictures {
    param($Zip,$SheetXml,[string]$SheetPath,[array]$Images,[string]$RunId,$ContentTypes,$WorkshopImageMap)
    if ($Images.Count -eq 0) { return }
    $mainNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
    $relNs = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
    $pkgRelNs = 'http://schemas.openxmlformats.org/package/2006/relationships'
    $drawNs = 'http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing'
    $pathLeaf = [IO.Path]::GetFileName($SheetPath)
    $sheetRelPath = 'xl/worksheets/_rels/' + $pathLeaf + '.rels'
    $relXml = Get-TsmTemplateXml $Zip $sheetRelPath
    if ($null -eq $relXml) { $relXml=New-Object Xml.XmlDocument; $relXml.LoadXml('<Relationships xmlns="' + $pkgRelNs + '"/>') }
    $existingIds = @{}; foreach ($r in @($relXml.DocumentElement.ChildNodes)) { if($r -is [Xml.XmlElement]){ $existingIds[[string]$r.GetAttribute('Id')]=$true } }
    $drawingNode = $SheetXml.DocumentElement.GetElementsByTagName('drawing',$mainNs) | Select-Object -First 1
    $drawPath = ''
    if ($null -ne $drawingNode) {
        $existingRelId = $drawingNode.GetAttribute('id',$relNs)
        $match = @($relXml.DocumentElement.ChildNodes | Where-Object { $_ -is [Xml.XmlElement] -and $_.GetAttribute('Id') -eq $existingRelId })
        if ($match.Count -ne 1) { throw "Template drawing relationship missing for $SheetPath" }
        $target = [string]$match[0].GetAttribute('Target')
        if ($target -notmatch '^(?:\.\./drawings/|/xl/drawings/)([^/]+\.xml)$') { throw 'Unsupported existing template drawing target' }
        $drawPath='xl/drawings/' + $matches[1]
    } else {
        $drawPath='xl/drawings/tsm-template-' + $RunId + '-' + $pathLeaf + '.xml'
        $rid=1; while ($existingIds.ContainsKey('rId'+$rid)) { $rid++ }
        $relEntry=$relXml.CreateElement('Relationship',$pkgRelNs)
        $relEntry.SetAttribute('Id','rId'+$rid)
        $relEntry.SetAttribute('Type',$relNs+'/drawing')
        $relEntry.SetAttribute('Target','../drawings/'+[IO.Path]::GetFileName($drawPath))
        [void]$relXml.DocumentElement.AppendChild($relEntry)
        $drawingNode=$SheetXml.CreateElement('drawing',$mainNs)
        $relAttr=$SheetXml.CreateAttribute('r','id',$relNs); $relAttr.Value='rId'+$rid
        [void]$drawingNode.Attributes.Append($relAttr)
        [void]$SheetXml.DocumentElement.AppendChild($drawingNode)
        $override=$ContentTypes.CreateElement('Override','http://schemas.openxmlformats.org/package/2006/content-types')
        $override.SetAttribute('PartName','/'+$drawPath)
        $override.SetAttribute('ContentType','application/vnd.openxmlformats-officedocument.drawing+xml')
        [void]$ContentTypes.DocumentElement.AppendChild($override)
    }
    $drawXml=Get-TsmTemplateXml $Zip $drawPath
    if ($null -eq $drawXml) {
        $drawXml=New-Object Xml.XmlDocument
        $drawXml.LoadXml('<xdr:wsDr xmlns:xdr="'+$drawNs+'" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="'+$relNs+'"/>')
    }
    $drawRelPath='xl/drawings/_rels/'+[IO.Path]::GetFileName($drawPath)+'.rels'
    $drawRels=Get-TsmTemplateXml $Zip $drawRelPath
    if ($null -eq $drawRels) { $drawRels=New-Object Xml.XmlDocument; $drawRels.LoadXml('<Relationships xmlns="'+$pkgRelNs+'"/>') }
    $imageNum=0
    $ids=@{}; foreach ($r in @($drawRels.DocumentElement.ChildNodes)) { if($r -is [Xml.XmlElement]){ $ids[[string]$r.GetAttribute('Id')]=$true } }
    $contentTypeNs='http://schemas.openxmlformats.org/package/2006/content-types'
    $hasPng=$false
    foreach ($n in @($ContentTypes.DocumentElement.ChildNodes)) { if ($n.LocalName -eq 'Default' -and $n.GetAttribute('Extension') -eq 'png') { $hasPng=$true } }
    if (-not $hasPng) {
        $d=$ContentTypes.CreateElement('Default',$contentTypeNs);$d.SetAttribute('Extension','png');$d.SetAttribute('ContentType','image/png');[void]$ContentTypes.DocumentElement.AppendChild($d)
    }
    foreach($img in $Images){
        $imageNum++
        $fileName='tsm-'+$RunId+'-'+$pathLeaf+'-'+$imageNum+'.png'
        $mediaPath='xl/media/'+$fileName
        if($null -ne $Zip.GetEntry($mediaPath)){throw 'Generated image path collision'}
        Write-TsmZipBinaryEntry $Zip $mediaPath $img.Source
        $rid=1;while($ids.ContainsKey('rId'+$rid)){$rid++}
        $ids['rId'+$rid]=$true
        $r=$drawRels.CreateElement('Relationship',$pkgRelNs)
        $r.SetAttribute('Id','rId'+$rid)
        $r.SetAttribute('Type',$relNs+'/image')
        $r.SetAttribute('Target','../media/'+$fileName)
        [void]$drawRels.DocumentElement.AppendChild($r)
        $size=Get-TsmPngPixelDimensions $img.Source
        # Fit image inside the preformatted Excel row, with a small safety margin.
        $limitHeight=if($null -ne $img.MaxHeightPx){[double]$img.MaxHeightPx}else{60.0}
        $scale=[math]::Min(165.0 / $size.Width,$limitHeight / $size.Height)
        $cx=[long][math]::Round($size.Width*$scale*9525)
        $cy=[long][math]::Round($size.Height*$scale*9525)
        $anchor='<xdr:oneCellAnchor xmlns:xdr="'+$drawNs+'" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="'+$relNs+'"><xdr:from><xdr:col>'+$img.Col+'</xdr:col><xdr:colOff>76200</xdr:colOff><xdr:row>'+$img.Row+'</xdr:row><xdr:rowOff>76200</xdr:rowOff></xdr:from><xdr:ext cx="'+$cx+'" cy="'+$cy+'"/><xdr:pic><xdr:nvPicPr><xdr:cNvPr id="'+(20000+$imageNum)+'" name="TopSolid tool '+$imageNum+'"/><xdr:cNvPicPr><a:picLocks noChangeAspect="1"/></xdr:cNvPicPr></xdr:nvPicPr><xdr:blipFill><a:blip r:embed="rId'+$rid+'"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill><xdr:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="'+$cx+'" cy="'+$cy+'"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic><xdr:clientData/></xdr:oneCellAnchor>'
        if($null -ne $WorkshopImageMap){
            $asset=if($img.PSObject.Properties['WorkshopAsset'] -and $img.WorkshopAsset){[string]$img.WorkshopAsset}else{[IO.Path]::GetFileNameWithoutExtension([string]$img.Source)}
            if($asset -match '^tool-[0-9]{3,6}$'){
                [void]$WorkshopImageMap.Add([pscustomobject]@{asset=$asset;media=$mediaPath;drawing=$drawPath;rid=('rId'+$rid);max_height=$limitHeight})
            }
        }
        $anchorDoc=New-Object Xml.XmlDocument
        $anchorDoc.LoadXml($anchor)
        [void]$drawXml.DocumentElement.AppendChild($drawXml.ImportNode($anchorDoc.DocumentElement,$true))
    }
    Set-TsmTemplateXml $Zip $sheetRelPath $relXml
    Set-TsmTemplateXml $Zip $drawRelPath $drawRels
    Set-TsmTemplateXml $Zip $drawPath $drawXml
}
function Export-TsmExcelTemplate {
    param([string]$TemplatePath,[string]$OutputPath,$Data,[array]$ToolRows,[array]$OperationRows,[string]$ImageRoot,$WorkshopImageMap=$null)
    if(-not (Test-Path -LiteralPath $TemplatePath -PathType Leaf)){throw 'Excel template is missing'}
    if([IO.Path]::GetExtension($TemplatePath).ToLowerInvariant() -ne '.xlsx'){throw 'Only .xlsx Excel templates are supported'}
    if([IO.Path]::GetFullPath($TemplatePath) -eq [IO.Path]::GetFullPath($OutputPath)){throw 'Never overwrite the template itself'}
    [IO.File]::Copy($TemplatePath,$OutputPath,$true)
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip=[IO.Compression.ZipFile]::Open($OutputPath,[IO.Compression.ZipArchiveMode]::Update)
    try {
        foreach($entry in @($zip.Entries)){
            if($entry.FullName -match '(^|/)(vbaProject\.bin|externalLinks/)' -or $entry.FullName -match '(^|/)embeddings/'){
                throw 'Templates containing macros, embedded files or external links are not supported'
            }
        }
        $mainNs='http://schemas.openxmlformats.org/spreadsheetml/2006/main'
        $relNs='http://schemas.openxmlformats.org/officeDocument/2006/relationships'
        $wb=Get-TsmTemplateXml $zip 'xl/workbook.xml'
        $wbrels=Get-TsmTemplateXml $zip 'xl/_rels/workbook.xml.rels'
        $types=Get-TsmTemplateXml $zip '[Content_Types].xml'
        if($null -eq $wb -or $null -eq $wbrels -or $null -eq $types){throw 'Invalid OOXML template: workbook/relations/types missing'}
        $shared=@()
        $sst=Get-TsmTemplateXml $zip 'xl/sharedStrings.xml'
        if($null -ne $sst){
            foreach($si in @($sst.DocumentElement.ChildNodes)){
                $parts=@($si.GetElementsByTagName('t',$mainNs) | ForEach-Object { [string]$_.InnerText })
                $shared+=($parts -join '')
            }
        }
        $relMap=@{}; foreach($r in @($wbrels.DocumentElement.ChildNodes)){ if($r -is [Xml.XmlElement]){ $relMap[[string]$r.GetAttribute('Id')]=[string]$r.GetAttribute('Target') } }
        $meta=New-TsmTemplateMaps $Data $ToolRows $OperationRows
        $runId=[guid]::NewGuid().ToString('N')
        $sheetCount=0
        foreach($sheet in @($wb.GetElementsByTagName('sheet',$mainNs))){
            if($sheet.GetAttribute('name') -in @('Champs disponibles','Template help','TemplateHelp')){continue}
            $rid=$sheet.GetAttribute('id',$relNs)
            if(-not $relMap.ContainsKey($rid)){throw ('Template sheet relationship missing: '+$rid)}
            $target=$relMap[$rid]
            if($target -match '^/xl/worksheets/([^/]+\.xml)$'){ $path='xl/worksheets/'+$matches[1] }
            elseif($target -match '^worksheets/([^/]+\.xml)$'){$path='xl/worksheets/'+$matches[1]}
            else {throw 'Unsupported worksheet path in template'}
            $xml=Get-TsmTemplateXml $zip $path
            if($null -eq $xml){throw "Template worksheet missing: $path"}
            $sheetCount++
            $compactDimensions=([IO.Path]::GetFileName($TemplatePath) -eq 'TopSolid_Modele_Atelier_Pro_v5_3.xlsx')
            $toolSlots=0;$opSlots=0;$pics=New-Object System.Collections.ArrayList
            foreach($row in @($xml.GetElementsByTagName('row',$mainNs))){
                $cells=@($row.GetElementsByTagName('c',$mainNs))
                $texts=@($cells | ForEach-Object { Get-TsmTemplateCellText $_ $shared $mainNs })
                $line=$texts -join ' '
                $isTool=($line -match '\{\{tool\.[a-z_]+\}\}')
                $isOp=($line -match '\{\{operation\.[a-z_]+\}\}')
                if($isTool -and $isOp){throw 'Do not mix tool and operation placeholders on one row'}
                $rowMap=@{}
                $sourceRow=$null
                $slotMissing=$false
                if($isTool){
                    if($toolSlots -lt $ToolRows.Count){$sourceRow=$ToolRows[$toolSlots];$rowMap=Get-TsmToolTemplateMap $sourceRow}
                    else{$slotMissing=$true; $row.SetAttribute('hidden','1')}
                    $toolSlots++
                } elseif($isOp){
                    if($opSlots -lt $OperationRows.Count){$sourceRow=$OperationRows[$opSlots];$rowMap=Get-TsmOperationTemplateMap $sourceRow}
                    else{$slotMissing=$true;$row.SetAttribute('hidden','1')}
                    $opSlots++
                }
                $values=@{};foreach($k in $meta.Keys){$values[$k]=$meta[$k]};foreach($k in $rowMap.Keys){$values[$k]=$rowMap[$k]}
                for($i=0;$i -lt $cells.Count;$i++){
                    $cell=$cells[$i];$original=[string]$texts[$i]
                    if($compactDimensions){
                        if($original -eq "R BEC`nmm"){Set-TsmTemplateCell $cell "Ø / R`nmm" $mainNs;continue}
                        if($original -eq 'Ø CORR.'){Set-TsmTemplateCell $cell "Ø / R CORR.`nmm" $mainNs;continue}
                        if($original -eq '{{operation.nose_radius}}'){$original='{{operation.tool_dimension}}'}
                        if($original -eq '{{operation.compensation_diameter}}'){$original='{{operation.correction_dimension}}'}
                    }
                    if($original -notmatch '\{\{'){continue}
                    $matchesInText=[regex]::Matches($original,'\{\{(project|tool|operation)\.[a-z_]+\}\}')
                    if($matchesInText.Count -eq 0){continue}
                    $newText=$original
                    $numeric=$null
                    foreach($m in @($matchesInText)){
                        $key=$m.Value.Substring(2,$m.Value.Length-4)
                        if($slotMissing){$replacement=''}
                        elseif(-not $values.ContainsKey($key)){throw "Unknown template placeholder $($m.Value) in $path"}
                        else{$replacement=$values[$key]}
                        if($key -in @('tool.image','operation.image') -and -not $slotMissing){
                            if($original.Trim() -ne $m.Value){throw "Image marker must be alone in $($cell.GetAttribute('r'))"}
                            $column=Get-TsmTemplateColumnIndex $cell.GetAttribute('r')
                            $numrow=[int]$row.GetAttribute('r')
                            $relative=if($isTool){[string](Get-TsmProperty $sourceRow 'Apercu')}else{[string](Get-TsmProperty $sourceRow 'ApercuOutil')}
                            $image=Get-TsmTemplateSafePicture $relative $ImageRoot
                            $workshopAsset=''
                            if($null -ne $WorkshopImageMap){
                                $workshopAsset=[string](Get-TsmProperty $sourceRow 'WorkshopAsset')
                                if($workshopAsset -notmatch '^tool-[0-9]{3,6}$'){$workshopAsset=''}
                                if($workshopAsset -and -not $image){
                                    $placeholder=Join-Path $ImageRoot 'thumbs/workshop-no-preview.png'
                                    if($null -ne (Get-TsmPngPixelDimensions $placeholder)){$image=$placeholder}
                                }
                            }
                            if($image){
                                $points=52.0
                                $rawHeight=[string]$row.GetAttribute('ht')
                                if($rawHeight){
                                    $parsed=0.0
                                    if([double]::TryParse($rawHeight,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$parsed) -and $parsed -gt 0){$points=$parsed}
                                }
                                $limit=[math]::Min(95.0,[math]::Max(20.0,$points*96.0/72.0-15.0))
                                [void]$pics.Add([pscustomobject]@{Source=$image;Col=$column;Row=$numrow-1;MaxHeightPx=$limit;WorkshopAsset=$workshopAsset})
                            }
                        }
                        if($original.Trim() -eq $m.Value -and $null -ne $replacement -and $replacement -is [ValueType]){$numeric=$replacement}
                        $newText=$newText.Replace($m.Value,[string]$replacement)
                    }
                    if($null -ne $numeric){Set-TsmTemplateCell $cell $numeric $mainNs}
                    else{Set-TsmTemplateCell $cell $newText $mainNs}
                }
            }
            if($toolSlots -gt 0 -and $toolSlots -lt $ToolRows.Count){throw "Template has $toolSlots tool slots but export needs $($ToolRows.Count). Copy a placeholder row in Excel."}
            if($opSlots -gt 0 -and $opSlots -lt $OperationRows.Count){throw "Template has $opSlots operation slots but export needs $($OperationRows.Count). Copy a placeholder row in Excel."}
            Set-TsmTemplateSheetPictures $zip $xml $path @($pics) $runId $types $WorkshopImageMap
            Set-TsmTemplateXml $zip $path $xml
        }
        if($sheetCount -eq 0){throw 'No data sheets found in template'}
        Set-TsmTemplateXml $zip '[Content_Types].xml' $types
    } finally { $zip.Dispose() }
    # Validate every XML part, not just the presence of workbook.xml. This catches
    # namespace errors before Excel tries to repair a generated workbook.
    $check=[IO.Compression.ZipFile]::OpenRead($OutputPath)
    $invalid = $null
    try {
        if($null -eq $check.GetEntry('xl/workbook.xml')){throw 'Generated template workbook is missing xl/workbook.xml'}
        foreach($entry in @($check.Entries)) {
            if($entry.FullName -notmatch '\.(xml|rels)$' -and $entry.FullName -ne '[Content_Types].xml'){continue}
            $reader=[IO.StreamReader]::new($entry.Open(),[Text.Encoding]::UTF8,$true)
            try {
                $xmlCheck = New-Object Xml.XmlDocument
                $xmlCheck.XmlResolver = $null
                $xmlCheck.LoadXml($reader.ReadToEnd())
            } finally { $reader.Dispose() }
        }
    } catch { $invalid = $_ }
    finally { $check.Dispose() }
    if($null -ne $invalid) {
        Remove-Item -LiteralPath $OutputPath -Force -ErrorAction SilentlyContinue
        throw ('Invalid generated Excel XML; output removed: '+[string]$invalid.Exception.Message)
    }
    return $OutputPath
}
