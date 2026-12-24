# v9.18.1 structured CAM + TopSolid function exports.
# Pure PowerShell 5.1 + built-in .NET: no Excel/COM, NuGet, Python or internet.
. (Join-Path $PSScriptRoot 'Native-ToolMetadata.ps1')

function Get-TsmProperty {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return $Object[$Name] }
        return $null
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $null }
    return $prop.Value
}

function Get-TsmFunctionRows {
    param($Tool)
    $output = New-Object System.Collections.ArrayList
    $text = [string](Get-TsmProperty $Tool 'PdmFunctionText')
    $componentText=[string](Get-TsmProperty $Tool 'ComponentToolText')
    if($componentText){$text += [Environment]::NewLine + $componentText}
    $componentName=''
    $componentProperties=@{}
    $context = @{}
    foreach ($line in ($text -split '\r?\n')) {
        if ($line -match '^COMPONENT:\s*(.+)$') { $componentName=$matches[1].Trim();$componentProperties=@{};$context=@{};continue }
        if($componentName -and $line -match '^COMPONENT (MANUFACTURER PN|MANUFACTURER|PART NUMBER|COMPLEMENTARY PN):\s*(.*)$'){$componentProperties[$matches[1]]=$matches[2].Trim();continue}
        if ($line -match '^DOCUMENT PARAMETERS\s*$') { $context=@{};continue }
        if ($line -match '^FUNCTION:\s*(.*?)\s*(?:<([^<>]+)>)?\s*$') {
            $context = @{
                Name = $matches[1].Trim(); Occurrence = [string]$matches[2]
                Definition = ''; DefinitionPdm = ''; DefinitionPdmId = ''; Internal = ''
            }
            continue
        }
        if ($context.Count -eq 0) { continue }
        if ($line -match '^\s*(internal|occurrence|definition|def PDM|def PDM ID)\s*:\s*(.*?)\s*$') {
            $key = $matches[1]; $value = $matches[2].Trim()
            switch -Regex ($key) {
                '^internal$' { $context.Internal = $value }
                '^occurrence$' { $context.Occurrence = $value }
                '^definition$' { $context.Definition = $value }
                '^def PDM$' { $context.DefinitionPdm = $value }
                '^def PDM ID$' { $context.DefinitionPdmId = $value }
            }
            continue
        }
        if ($line -match '^\s{3,}(.+?)\s{2,}([A-Za-z][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') {
            $param = $matches[1].Trim(); $kind = $matches[2]; $display = $matches[3].Trim()
            $number = $null; $unit = ''
            if ($display -match '^([-+]?\d+(?:[.,]\d+)?)\s*(mm|deg)\b') {
                $unit = $matches[2]
                $number = [double]::Parse($matches[1].Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
            } elseif ($display -match '([-+]?\d+(?:[.,]\d+)?)\s*deg\b') {
                $unit = 'deg'; $number = [double]::Parse($matches[1].Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
            }
            [void]$output.Add([pscustomobject][ordered]@{
                T = Get-TsmProperty $Tool 'ToolNumber'; PdmId = Get-TsmProperty $Tool 'PdmId'
                Outil = Get-TsmProperty $Tool 'PdmName'; Fabricant = $(if($componentName){$componentProperties['MANUFACTURER']}else{Get-TsmProperty $Tool 'Manufacturer'})
                Reference = $(if($componentName){$componentProperties['PART NUMBER']}else{Get-TsmProperty $Tool 'PartNumber'})
                ReferenceFabricant = $(if($componentName){$componentProperties['MANUFACTURER PN']}else{Get-TsmProperty $Tool 'ManufacturerPartNumber'})
                Fonction = $context.Name; Occurrence = $context.Occurrence; Definition = $context.Definition
                DefinitionPdm = $context.DefinitionPdm; DefinitionPdmId = $context.DefinitionPdmId
                Composant = $componentName
                Parametre = $param; Type = $kind; ValeurTopSolid = $display
                ValeurNumerique = $number; Unite = $unit
            })
        }
    }
    return @($output)
}

# Turning is not a milling cutter: geometry for insert, toolholder and orientation
# is often stored under different TopSolid function publishing names. Retain all
# raw rows in Fonctions, and lift verified turning-specific values into Outils.
function ConvertTo-TsmTurningNormalizedName {
    param([string]$Name)
    if([string]::IsNullOrWhiteSpace($Name)){return ''}
    $decomposed=$Name.Normalize([Text.NormalizationForm]::FormD)
    $sb=New-Object Text.StringBuilder
    foreach($ch in $decomposed.ToCharArray()) {
        if([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [Globalization.UnicodeCategory]::NonSpacingMark){[void]$sb.Append($ch)}
    }
    return ([regex]::Replace($sb.ToString().ToLowerInvariant(),'[^a-z0-9]',''))
}

# CAM Tool.GetParameters also publishes *component document properties* even when
# the PDM assembly traversal returns none. Every property is grouped by the
# source TopSolid Component* path, never by a repeated name or T number.
function Get-TsmCamToolComponents {
    param([string]$CamParameterText,[array]$ParameterRows=@())
    $ParameterRows=@($ParameterRows|Where-Object {$null -ne $_})
    $components=[ordered]@{}
    $active=''
    # Prefer native records: localized labels alone cannot identify ownership.
    $records=@()
    if($ParameterRows.Count){$records=$ParameterRows}else{
        foreach($line in ($CamParameterText -split '\r?\n')){
            if($line -match '^\s*(.*?)\s*=\s*(.*?)\s*$'){$records+=@([pscustomobject]@{Name=$matches[1].Trim();FullName='';DisplayValue=$matches[2].Trim()})}
        }
    }
    foreach($record in $records) {
        $name=[string]$record.Name;$value=[string]$record.DisplayValue;$full=[string]$record.FullName
        $pathName=if($full){$full}else{$name}
        $explicit=$false
        if($pathName -match '^\$TopSolid\.Cam\.NC\.Kernel\.DB\.Tools\.Entities\.Tool\.Component([A-Za-z0-9_]+)\.(.+)$'){
            $active=$matches[1];$suffix=$matches[2];$explicit=$true
            if(-not $components.Contains($active)){
                $role=if($active -match '^Insert\d*$'){'Insert'}elseif($active -eq 'ToolBody'){'Body'}elseif($active -match '^ToolHolder'){'Holder'}elseif($active -match '(?i)adapter|adaptor|extension|reduction|collet|sleeve'){'Adapter'}else{'Other'}
                $components[$active]=[pscustomobject]@{Path=$active;Role=$role;Name='';Manufacturer='';ManufacturerPartNumber='';PartNumber='';ComplementaryPartNumber='';Code='';Designation='';Description='';Comment='';Evidence=@();Conflicts=@()}
            }
            # A technical group marker is not a document property.
            if($suffix -match '(^|\.)InvalidDocument$'){continue}
            if($name -eq $pathName){$name=($suffix -split '\.')[-1]}
        }elseif($pathName -match '^\$TopSolid\.Cam\.NC\.Kernel\.DB\.Tools\.Entities\.Tool\.'){
            $active='';continue
        }elseif($full){
            # Unknown technical owner must never inherit the previous component.
            $active='';continue
        }
        if(-not $active -or -not $components.Contains($active)){continue}
        $item=$components[$active]
        $key=ConvertTo-TsmTurningNormalizedName $name
        $field=switch($key){
            'nom' {'Name'} 'name' {'Name'} 'designation' {'Designation'}
            'fabricant' {'Manufacturer'} 'manufacturer' {'Manufacturer'}
            'referencefabricant' {'ManufacturerPartNumber'} 'manufacturerpartnumber' {'ManufacturerPartNumber'}
            'numeropiecefabricant' {'ManufacturerPartNumber'}
            'reference' {'PartNumber'} 'partnumber' {'PartNumber'}
            'referencecomplementaire' {'ComplementaryPartNumber'} 'complementarypartnumber' {'ComplementaryPartNumber'}
            'code' {'Code'} 'description' {'Description'}
        }
        # Try the invariant leaf for installations with another UI language.
        if($explicit){
            $leaf=($suffix -split '\.')[-1]
            if($leaf -in @('Name','Designation','Manufacturer','ManufacturerPartNumber','PartNumber','ComplementaryPartNumber','Code','Description','Comment')){$field=$leaf}
            if($leaf -eq 'ErpPartNumber'){$field='ComplementaryPartNumber'}
        }
        if($field -and $value){
            $item.Evidence+=@([pscustomobject]@{Field=$field;FullName=$full;Name=$name;Value=$value;Scope=$(if($explicit){'native_path'}else{'legacy_text_group'})})
            if($item.$field -and $item.$field -ne $value){$item.Conflicts+=@($field)}
            elseif($item.Conflicts -notcontains $field){$item.$field=$value}
        }
    }
    foreach($item in $components.Values){foreach($field in @($item.Conflicts|Select-Object -Unique)){$item.$field=''}}
    return @($components.Values | Where-Object { $_.Evidence.Count })
}
function Get-TsmCamToolComponentText {
    param([string]$CamParameterText,[array]$ParameterRows=@())
    $lines=New-Object System.Collections.Generic.List[string]
    foreach($c in @(Get-TsmCamToolComponents $CamParameterText $ParameterRows)){
        $name=if($c.Name){$c.Name}elseif($c.Designation){$c.Designation}else{$c.Path}
        [void]$lines.Add('COMPONENT: '+$name+' | CAM '+$c.Path)
        [void]$lines.Add('COMPONENT ROLE: '+$c.Role)
        if($c.Manufacturer){[void]$lines.Add('COMPONENT MANUFACTURER: '+$c.Manufacturer)}
        if($c.ManufacturerPartNumber){[void]$lines.Add('COMPONENT MANUFACTURER PN: '+$c.ManufacturerPartNumber)}
        if($c.PartNumber){[void]$lines.Add('COMPONENT PART NUMBER: '+$c.PartNumber)}
        if($c.ComplementaryPartNumber){[void]$lines.Add('COMPONENT COMPLEMENTARY PN: '+$c.ComplementaryPartNumber)}
        if($c.Code){[void]$lines.Add('COMPONENT CODE: '+$c.Code)}
        if($c.Description){[void]$lines.Add('COMPONENT DESCRIPTION: '+$c.Description)}
        if($c.Designation){[void]$lines.Add('COMPONENT DESIGNATION: '+$c.Designation)}
        if($c.Comment){[void]$lines.Add('COMPONENT COMMENT: '+$c.Comment)}
    }
    return ($lines.ToArray() -join [Environment]::NewLine)
}
function Get-TsmCamPublishedToolProjection {
    param([string]$CamParameterText)
    foreach($line in ($CamParameterText -split '\r?\n')){
        if($line -match '^\s*SortieQueueOutil\s*=\s*([-+]?\d+(?:[.,]\d+)?)\s*mm\s*$'){
            return ($matches[1].Replace(',','.'))
        }
    }
    return ''
}

function Get-TsmTurningValues {
    param($Tool,[array]$FunctionRows)
    $result=[ordered]@{
        Plaquette='';PorteOutil='';RayonBec='';AngleAttaque='';AngleDepouille=''
        AngleInclinaison='';AnglePointe='';Sens='';Orientation='';Sortie=''
        CorrecteurX='';CorrecteurZ='';LongueurArete='';EpaisseurPlaquette=''
    }
    $patterns=[ordered]@{
        Plaquette='(?i)^(?:InsertDesignation|InsertReference|InsertName|InsertCode|InsertISO|Plaquette|DesignationPlaquette|ReferencePlaquette|ISOInsert)$'
        PorteOutil='(?i)^(?:HolderReference|HolderName|ToolHolder|ToolHolderName|ToolholderDesignation|PorteOutil|ReferencePorteOutil)$'
        RayonBec='(?i)^(?:NoseRadius|ToolNoseRadius|TipRadius|InsertCornerRadius|InsertRadius|RayonBec|CornerRadius)$'
        AngleAttaque='(?i)^(?:ApproachAngle|LeadAngle|EnteringAngle|CuttingEdgeAngle|PrincipalCuttingEdgeAngle|AngleAttaque|KappaR)$'
        AngleDepouille='(?i)^(?:ClearanceAngle|ReliefAngle|InsertClearanceAngle|AngleDepouille)$'
        AngleInclinaison='(?i)^(?:InclinationAngle|CuttingEdgeInclination|AngleInclinaison)$'
        AnglePointe='(?i)^(?:NoseAngle|InsertAngle|IncludedAngle|PointAngle|AnglePointe)$'
        Sens='(?i)^(?:Handedness|ToolHand|LeftHand|RightHand|CuttingDirection|SensCoupe|SensGauche)$'
        Orientation='(?i)^(?:ToolOrientation|InsertOrientation|HolderOrientation|OrientationOutil|Orientation)$'
        Sortie='(?i)^(?:Overhang|StickOut|Stickout|GaugeLength|Protrusion|SortieOutil|OverLength)$'
        CorrecteurX='(?i)^(?:OffsetX|XOffset|ToolOffsetX|CorrectorX|CorrecteurX)$'
        CorrecteurZ='(?i)^(?:OffsetZ|ZOffset|ToolOffsetZ|CorrectorZ|CorrecteurZ)$'
        LongueurArete='(?i)^(?:CuttingEdgeLength|InsertEdgeLength|LongueurArete)$'
        EpaisseurPlaquette='(?i)^(?:InsertThickness|InsertHeight|EpaisseurPlaquette)$'
    }
    # TopSolid may publish localized display labels rather than internal names.
    # Normalize accents and whitespace, then match only explicit geometry labels.
    $localized=[ordered]@{
        Plaquette='^(?:designationplaquette|referenceplaquette|plaquetteiso|insertdesignation|insertreference|plaquette|insertiso)$'
        PorteOutil='^(?:porteoutil|referenceporteoutil|designationporteoutil|toolholder|holderreference|toolholderreference)$'
        RayonBec='^(?:rayondebec|rayonbec|rayondenez|rayonpointe|rayonplaquette|noseradius|cornerradius)$'
        AngleAttaque='^(?:angledattaque|angledentree|angledepenetration|angleprincipaldecoupe|approachangle|leadangle|enteringangle)$'
        AngleDepouille='^(?:anglededepouille|angledepouille|clearanceangle|reliefangle)$'
        AngleInclinaison='^(?:angledinclinaison|angleinclinaison|inclinationangle)$'
        AnglePointe='^(?:angledelapointe|anglepointe|angleducoin|noseangle|insertangle)$'
        Sens='^(?:sensdecoupe|sensoutil|maindoutil|handedness|leftorright|sensgauche)$'
        Orientation='^(?:orientationoutil|orientationplaquette|orientationporteoutil|toolorientation|insertorientation|holderorientation)$'
        Sortie='^(?:sortieoutil|longueurdesortie|porteafaux|depassement|stickout|overhang)$'
        CorrecteurX='^(?:correcteurx|correctionx|decalagex|offsetx|tooloffsetx)$'
        CorrecteurZ='^(?:correcteurz|correctionz|decalagez|offsetz|tooloffsetz)$'
        LongueurArete='^(?:longueurdarete|longueuraretecoupe|longueurdecoupeplaquette|cuttingedgelength)$'
        EpaisseurPlaquette='^(?:epaisseurplaquette|epaisseurdelaplaquette|insertthickness)$'
    }
    $found=New-Object System.Collections.Generic.List[string]
    $sources=New-Object System.Collections.Generic.List[string]
    foreach($entry in @($FunctionRows)) {
        $name=[string]$entry.Parametre
        $norm=ConvertTo-TsmTurningNormalizedName $name
        $value=[string]$entry.ValeurTopSolid
        if(-not $name -or -not $value -or $value -eq '<empty>'){continue}
        foreach($key in $patterns.Keys){
            if(-not $result[$key] -and ($name -match $patterns[$key] -or $norm -match $localized[$key])) {
                $result[$key]=$value
                $provenance=[string]$entry.Fonction
                if($entry.Composant){$provenance='component '+[string]$entry.Composant+' / '+$provenance}
                [void]$sources.Add(($key+': '+$provenance+' / '+$name))
                [void]$found.Add(($key+': '+$value))
            }
        }
    }
    # Include document and CAM occurrence parameters if they expose one of the
    # verified names. Each value is raw TopSolid text; no unit conversion.
    foreach($kind in @('PdmParameterText','CamParameterText','ComponentToolText')) {
        $text=[string](Get-TsmProperty $Tool $kind)
        foreach($line in ($text -split '\r?\n')) {
            if($line -match '^\s*(.*?)\s{2,}(?:[A-Za-z][A-Za-z0-9_]*\s*)?=\s*(.*?)\s*$'){
                $name=$matches[1].Trim();$value=$matches[2].Trim()
            }elseif($line -match '^\s*(.*?)\s*=\s*(.*?)\s*$'){
                $name=$matches[1].Trim();$value=$matches[2].Trim()
            }else{continue}
            if(-not $value -or $value -eq '<empty>'){continue}
            $norm=ConvertTo-TsmTurningNormalizedName $name
            foreach($key in $patterns.Keys){
                if(-not $result[$key] -and ($name -match $patterns[$key] -or $norm -match $localized[$key])) {
                    $result[$key]=$value
                    [void]$sources.Add(($key+': '+$kind+' / '+$name))
                    [void]$found.Add(($key+': '+$value))
                }
            }
        }
    }
    # The CAM occurrence holds component PDM properties with precise Component*
    # origins. Prefer these explicit identities over generic machine 'Tourelle'.
    $camText=[string](Get-TsmProperty $Tool 'CamParameterText')
    $components=@(Get-TsmCamToolComponents $camText @(Get-TsmProperty $Tool 'CamParameterRows'))
    foreach($c in $components){
        if($c.Role -eq 'Insert' -and -not $result.Plaquette){
            $result.Plaquette=if($c.ManufacturerPartNumber){$c.ManufacturerPartNumber}elseif($c.Code){$c.Code}else{$c.Name}
            [void]$sources.Add('Plaquette: CAM Component'+$c.Path+' / '+$c.Name)
        }
    }
    # The turning toolholder is the body that carries the insert. The separate
    # machine-side holder is reported as "Support"; use it only without a body.
    foreach($role in @('Body','Holder')){
        $c=@($components | Where-Object {$_.Role -eq $role -and $_.Name} | Select-Object -First 1)
        if($c.Count -eq 0 -or ($role -eq 'Holder' -and $result.PorteOutil)){continue}
        $result.PorteOutil=$c[0].Name
        [void]$sources.Add('PorteOutil: CAM Component'+$c[0].Path+' / '+$c[0].Name)
        break
    }
    $projection=Get-TsmCamPublishedToolProjection $camText
    if($projection -and $projection -match '^[-+]?\d+(?:\.\d+)?$'){
        $result.Sortie=([double]::Parse($projection,[Globalization.CultureInfo]::InvariantCulture)).ToString('0.###',[Globalization.CultureInfo]::GetCultureInfo('fr-FR'))+' mm'
        [void]$sources.Add('Sortie: CAM Tool / SortieQueueOutil')
    }
    if($result.Plaquette){[void]$found.Add('Plaquette: '+$result.Plaquette)}
    if($result.PorteOutil){[void]$found.Add('Corps outil: '+$result.PorteOutil)}
    if($result.Sortie){[void]$found.Add('Sortie: '+$result.Sortie)}
    $result['DetailsTournage']=$found.ToArray() -join [Environment]::NewLine
    $result['SourcesTournage']=$sources.ToArray() -join [Environment]::NewLine
    return [pscustomobject]$result
}

function Get-TsmComponentParameterRows {
    param($Tool)
    $result=New-Object System.Collections.ArrayList
    $component=''
    $isDocumentParameters=$false
    foreach($line in (([string](Get-TsmProperty $Tool 'ComponentToolText')) -split '\r?\n')) {
        if($line -match '^COMPONENT:\s*(.+)$'){$component=$matches[1].Trim();$isDocumentParameters=$false;continue}
        if($component -and $line -match '^COMPONENT (PART NUMBER|MANUFACTURER|MANUFACTURER PN|COMPLEMENTARY PN):\s*(.*)$'){
            [void]$result.Add([pscustomobject][ordered]@{
                T=(Get-TsmProperty $Tool 'ToolNumber');Outil=(Get-TsmProperty $Tool 'PdmName')
                Composant=$component;Parametre=$matches[1];Type='PDM';ValeurTopSolid=$matches[2].Trim()
            })
            continue
        }
        if($line -match '^DOCUMENT PARAMETERS\s*$'){$isDocumentParameters=$true;continue}
        if($line -match '^FUNCTION:'){$isDocumentParameters=$false;continue}
        if(-not $isDocumentParameters -or -not $component){continue}
        if($line -match '^\s*(.*?)\s{2,}([A-Za-z][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$'){
            [void]$result.Add([pscustomobject][ordered]@{
                T=(Get-TsmProperty $Tool 'ToolNumber');Outil=(Get-TsmProperty $Tool 'PdmName')
                Composant=$component;Parametre=$matches[1].Trim();Type=$matches[2]
                ValeurTopSolid=$matches[3].Trim()
            })
        }
    }
    return @($result)
}

function Get-TsmFunctionValue {
    param([array]$Rows, [string]$Name, [string]$Definition = '')
    foreach ($row in $Rows) {
        if ([string]$row.Parametre -ne $Name) { continue }
        if ($Definition -and (([string]$row.Definition) -notmatch [regex]::Escape($Definition))) { continue }
        if ([string]$row.ValeurTopSolid -eq '<empty>') { continue }
        return $row.ValeurTopSolid
    }
    return ''
}

function Get-TsmFunctionNumber {
    param([array]$Rows, [string]$Name, [string]$Definition = '')
    foreach ($row in $Rows) {
        if ([string]$row.Parametre -ne $Name) { continue }
        if ($Definition -and (([string]$row.Definition) -notmatch [regex]::Escape($Definition))) { continue }
        if ($null -ne $row.ValeurNumerique) { return $row.ValeurNumerique }
    }
    return $null
}

function Get-TsmToolOffset {
    param([array]$Rows, [string]$OffsetDescription)
    $offsets = @($Rows | Where-Object { $_.Parametre -eq 'OffsetDescription' -and $_.ValeurTopSolid -eq $OffsetDescription })
    if ($offsets.Count -ne 1) { return $null }
    $occ = [string]$offsets[0].Occurrence
    $values = @($Rows | Where-Object { $_.Occurrence -eq $occ -and $_.Parametre -eq 'Offset2d' })
    if ($values.Count -ne 1) { return $null }
    return $values[0].ValeurNumerique
}

function Get-TsmOperationTool {
    param($Operation, [array]$Tools)
    # Use exactly the matching policy of the thumbnail exporter; no guessing by T.
    $index = Get-GammeMatchingToolIndex -Operation $Operation -Tools $Tools
    if ($index -lt 0) { return $null }
    return $Tools[$index]
}

function ConvertTo-TsmCsvSafe {
    param($Value)
    if ($null -eq $Value) { return '' }
    if ($Value -is [bool]) { return [string]$Value }
    if ($Value -is [byte] -or $Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal] -or $Value -is [single]) {
        return $Value.ToString([Globalization.CultureInfo]::InvariantCulture)
    }
    $s = [string]$Value
    # Never allow a manufacturer reference, tool name, or free-text parameter
    # to execute as a spreadsheet formula when opening CSV in Excel.
    if ($s -match '^\s*[=+@-]' -or $s -match '^[\t\r\n]') { return "'" + $s }
    return $s
}

function Export-TsmStructuredCsv {
    param([array]$Rows, [string]$Path)
    if ($Rows.Count -eq 0) { return $false }
    $safe = foreach ($row in $Rows) {
        $props = [ordered]@{}
        foreach ($prop in $row.PSObject.Properties) { $props[$prop.Name] = ConvertTo-TsmCsvSafe $prop.Value }
        [pscustomobject]$props
    }
    @($safe) | Export-Csv -LiteralPath $Path -NoTypeInformation -Delimiter ';' -Encoding UTF8
    return $true
}

function ConvertTo-TsmXml {
    param($Value)
    $s = [string]$Value
    # Reject invalid XML 1.0 control characters; TopSolid parameters may contain them.
    $s = [regex]::Replace($s, '[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]', '')
    return [System.Security.SecurityElement]::Escape($s)
}

function Get-TsmExcelColumn {
    param([int]$Index)
    $name = ''
    while ($Index -gt 0) {
        $Index--
        $name = ([string][char](65 + ($Index % 26))) + $name
        $Index = [int][math]::Floor($Index / 26)
    }
    return $name
}

function New-TsmSheetXml {
    param([array]$Rows, [string[]]$Columns, [hashtable]$ImageRows = @{})
    $hasImages = ($null -ne $ImageRows -and $ImageRows.Count -gt 0)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
    $lastColumn = Get-TsmExcelColumn $Columns.Count
    $lastRow = [math]::Max(1, $Rows.Count + 1)
    [void]$sb.Append('<dimension ref="A1:' + $lastColumn + $lastRow + '"/><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>')
    [void]$sb.Append('<sheetFormatPr defaultRowHeight="16"/><cols>')
    for ($i=0; $i -lt $Columns.Count; $i++) {
        $width = if ($Columns[$i] -eq 'ImageOutil' -and $Columns -contains 'Portee') { 45 } elseif ($Columns[$i] -eq 'ImageOutil') { 19 } elseif ($Columns[$i] -match 'Description|Parametre|Fonction|Operation|Fabricant|Reference|Outil|Chemin|TopSolid') { 27 } else { 16 }
        [void]$sb.Append('<col min="' + ($i+1) + '" max="' + ($i+1) + '" width="' + $width + '" customWidth="1"/>')
    }
    [void]$sb.Append('</cols><sheetData><row r="1">')
    for ($i=0; $i -lt $Columns.Count; $i++) {
        $ref = (Get-TsmExcelColumn ($i+1)) + '1'
        [void]$sb.Append('<c r="' + $ref + '" t="inlineStr" s="1"><is><t>' + (ConvertTo-TsmXml $Columns[$i]) + '</t></is></c>')
    }
    [void]$sb.Append('</row>')
    $rowIndex = 1
    foreach ($row in $Rows) {
        $rowIndex++
        if ($hasImages -and $ImageRows.ContainsKey($rowIndex)) {
             $rowHeight=if($Columns -contains 'Portee'){150}else{66}
            [void]$sb.Append('<row r="' + $rowIndex + '" ht="' + $rowHeight + '" customHeight="1">')
        } else {
            [void]$sb.Append('<row r="' + $rowIndex + '">')
        }
        for ($i=0; $i -lt $Columns.Count; $i++) {
            $val = Get-TsmProperty $row $Columns[$i]
            if ($null -eq $val -or [string]$val -eq '') { continue }
            $ref = (Get-TsmExcelColumn ($i+1)) + $rowIndex
            if ($val -is [int] -or $val -is [long] -or $val -is [double] -or $val -is [decimal] -or $val -is [single]) {
                $number = $val.ToString([Globalization.CultureInfo]::InvariantCulture)
                if ($number -notmatch '^(NaN|Infinity|-Infinity)$') {
                    [void]$sb.Append('<c r="' + $ref + '"><v>' + $number + '</v></c>'); continue
                }
            }
            if ($val -is [bool]) { $value = if ($val) {'1'} else {'0'}; [void]$sb.Append('<c r="' + $ref + '" t="b"><v>' + $value + '</v></c>'); continue }
            [void]$sb.Append('<c r="' + $ref + '" t="inlineStr"><is><t xml:space="preserve">' + (ConvertTo-TsmXml $val) + '</t></is></c>')
        }
        [void]$sb.Append('</row>')
    }
    [void]$sb.Append('</sheetData><autoFilter ref="A1:' + $lastColumn + $lastRow + '"/>')
    if ($hasImages) { [void]$sb.Append('<drawing r:id="rId1"/>') }
    [void]$sb.Append('</worksheet>')
    return $sb.ToString()
}

function Write-TsmZipEntry {
    param($Zip, [string]$Name, [string]$Content)
    $entry = $Zip.CreateEntry($Name, [System.IO.Compression.CompressionLevel]::Optimal)
    $stream = $entry.Open()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Content)
        $stream.Write($bytes, 0, $bytes.Length)
    } finally { $stream.Dispose() }
}

# Read only the PNG header. Missing/corrupt thumbnails are left out; never guess an image.
function Get-TsmPngPixelDimensions {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $fi = Get-Item -LiteralPath $Path
    if ($fi.Length -lt 24 -or $fi.Length -gt 5242880) { return $null }
    $stream = [IO.File]::OpenRead($Path)
    try {
        $header = New-Object byte[] 24
        if ($stream.Read($header, 0, 24) -ne 24) { return $null }
        $pngSig = [byte[]]@(137,80,78,71,13,10,26,10)
        for ($n=0; $n -lt 8; $n++) { if ($header[$n] -ne $pngSig[$n]) { return $null } }
        if ([Text.Encoding]::ASCII.GetString($header,12,4) -ne 'IHDR') { return $null }
        $width = ([int64]$header[16] -shl 24) -bor ([int64]$header[17] -shl 16) -bor ([int64]$header[18] -shl 8) -bor [int64]$header[19]
        $height = ([int64]$header[20] -shl 24) -bor ([int64]$header[21] -shl 16) -bor ([int64]$header[22] -shl 8) -bor [int64]$header[23]
        if ($width -lt 1 -or $height -lt 1 -or $width -gt 16384 -or $height -gt 16384) { return $null }
        return [pscustomobject]@{ Width=[int]$width; Height=[int]$height }
    } finally { $stream.Dispose() }
}

function Write-TsmZipBinaryEntry {
    param($Zip, [string]$Name, [string]$SourcePath)
    $entry = $Zip.CreateEntry($Name, [System.IO.Compression.CompressionLevel]::Optimal)
    $dest = $entry.Open()
    $source = $null
    try {
        $source = [IO.File]::OpenRead($SourcePath)
        $source.CopyTo($dest)
    } finally {
        if ($null -ne $source) { $source.Dispose() }
        $dest.Dispose()
    }
}

function Export-TsmXlsx {
    param([System.Collections.IDictionary]$Sheets, [string]$Path, [string]$ImageRoot = '')
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $count = $Sheets.Count
    if ($count -eq 0) { throw 'No XLSX sheets supplied' }
    $fullPath = [IO.Path]::GetFullPath($Path)
    $tempPath = $fullPath + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    $zip = $null
    try {
        $zip = [System.IO.Compression.ZipFile]::Open($tempPath, [System.IO.Compression.ZipArchiveMode]::Create)
        $types = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Default Extension="png" ContentType="image/png"/>'
        $wb = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
        $rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        $i = 0
        $mediaId = 0
        $mediaByPath = @{}
        foreach ($key in $Sheets.Keys) {
            $i++
            $name = [string]$key
            $spec = $Sheets[$key]
            $rows = @($spec.Rows)
            $columns = [string[]]@($spec.Columns)
            if ($columns.Count -eq 0) { throw "Missing column schema for sheet $name" }
            $types += '<Override PartName="/xl/worksheets/sheet' + $i + '.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
            $wb += '<sheet name="' + (ConvertTo-TsmXml $name) + '" sheetId="' + $i + '" r:id="rId' + $i + '"/>'
            $rels += '<Relationship Id="rId' + $i + '" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet' + $i + '.xml"/>'
            # Pictures are embedded in the XLSX, not linked to the export folder.
            # Only this export's known thumbs/tool-NNN.png names may be read.
            $images = New-Object System.Collections.ArrayList
            $imageRows = @{}
            $pictureColumn = [array]::IndexOf($columns, 'ImageOutil')
            $previewColumn = if ($name -eq 'Outils') { 'Apercu' } elseif ($name -eq 'Operations') { 'ApercuOutil' } elseif ($name -eq 'Apercus 3D') { 'Apercu' } else { '' }
            if ($ImageRoot -and $pictureColumn -ge 0 -and $previewColumn) {
                for ($rowNumber=0; $rowNumber -lt $rows.Count; $rowNumber++) {
                    $relative = [string](Get-TsmProperty $rows[$rowNumber] $previewColumn)
                    if ($name -eq 'Apercus 3D') { if ($relative -notmatch '^previews/(environment|reference|tool)-[0-9]{3,6}\.png$') { continue } } elseif ($relative -notmatch '^thumbs/tool-[0-9]{3,6}\.png$') { continue }
                    $source = Join-Path $ImageRoot ($relative -replace '/', [IO.Path]::DirectorySeparatorChar)
                    $size = Get-TsmPngPixelDimensions $source
                    if ($null -eq $size) { continue }
                    $pixelScale = if($name -eq 'Apercus 3D'){[math]::Min(290.0 / $size.Width,180.0 / $size.Height)}else{[math]::Min(112.0 / $size.Width,70.0 / $size.Height)}
                    $cx = [long][math]::Round($size.Width * $pixelScale * 9525)
                    $cy = [long][math]::Round($size.Height * $pixelScale * 9525)
                    [void]$images.Add([pscustomobject]@{ Source=$source; Row=$rowNumber+1; Col=$pictureColumn; Cx=$cx; Cy=$cy })
                    $imageRows[$rowNumber+2] = $true
                }
            }
            Write-TsmZipEntry $zip ('xl/worksheets/sheet' + $i + '.xml') (New-TsmSheetXml -Rows $rows -Columns $columns -ImageRows $imageRows)
            if ($images.Count -gt 0) {
                $types += '<Override PartName="/xl/drawings/drawing' + $i + '.xml" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>'
                $drawing = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
                $drawingRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                $pictureId = 0
                foreach ($pic in $images) {
                    $pictureId++
                    $sourceKey = [IO.Path]::GetFullPath($pic.Source)
                    if (-not $mediaByPath.ContainsKey($sourceKey)) {
                        $mediaId++
                        $mediaByPath[$sourceKey] = 'image' + $mediaId + '.png'
                        Write-TsmZipBinaryEntry $zip ('xl/media/' + $mediaByPath[$sourceKey]) $pic.Source
                    }
                    $drawingRels += '<Relationship Id="rId' + $pictureId + '" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/' + $mediaByPath[$sourceKey] + '"/>'
                    $drawing += '<xdr:oneCellAnchor><xdr:from><xdr:col>' + $pic.Col + '</xdr:col><xdr:colOff>76200</xdr:colOff><xdr:row>' + $pic.Row + '</xdr:row><xdr:rowOff>76200</xdr:rowOff></xdr:from><xdr:ext cx="' + $pic.Cx + '" cy="' + $pic.Cy + '"/>'
                    $drawing += '<xdr:pic><xdr:nvPicPr><xdr:cNvPr id="' + $pictureId + '" name="TopSolid tool ' + $pictureId + '"/><xdr:cNvPicPr><a:picLocks noChangeAspect="1"/></xdr:cNvPicPr></xdr:nvPicPr>'
                    $drawing += '<xdr:blipFill><a:blip r:embed="rId' + $pictureId + '"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>'
                    $drawing += '<xdr:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="' + $pic.Cx + '" cy="' + $pic.Cy + '"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic><xdr:clientData/></xdr:oneCellAnchor>'
                }
                $drawing += '</xdr:wsDr>'
                $drawingRels += '</Relationships>'
                Write-TsmZipEntry $zip ('xl/drawings/drawing' + $i + '.xml') $drawing
                Write-TsmZipEntry $zip ('xl/drawings/_rels/drawing' + $i + '.xml.rels') $drawingRels
                Write-TsmZipEntry $zip ('xl/worksheets/_rels/sheet' + $i + '.xml.rels') ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/drawing" Target="../drawings/drawing' + $i + '.xml"/></Relationships>')
            }
        }
        $types += '</Types>'; $wb += '</sheets></workbook>'
        $rels += '<Relationship Id="rId' + ($i+1) + '" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'
        Write-TsmZipEntry $zip '[Content_Types].xml' $types
        Write-TsmZipEntry $zip '_rels/.rels' '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'
        Write-TsmZipEntry $zip 'xl/workbook.xml' $wb
        Write-TsmZipEntry $zip 'xl/_rels/workbook.xml.rels' $rels
        Write-TsmZipEntry $zip 'xl/styles.xml' '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="10"/><name val="Aptos"/></font><font><b/><color rgb="FFFFFFFF"/><sz val="10"/><name val="Aptos"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF244360"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/></cellXfs></styleSheet>'
    } finally { if ($null -ne $zip) { $zip.Dispose() } }
    try { [IO.File]::Copy($tempPath, $fullPath, $true) } finally { if ([IO.File]::Exists($tempPath)) { [IO.File]::Delete($tempPath) } }
    return $fullPath
}

function Get-TsmNumericToolSortKey {
    param($Value)
    $raw = [string]$Value
    if ($raw -match '^\s*[Tt]?\s*(\d+)\s*$') {
        $number = [long]0
        if ([long]::TryParse($matches[1],[ref]$number)) { return $number }
    }
    return [long]::MaxValue
}

# Keep the turning insert nose radius separate from compensation diameter/radius.
# It can only come from the exact CAM-linked tool's verified turning function.
# A repeated T number or a shared PDM document is insufficient when native
# tool instances differ (e.g. turret T1-P1 versus T1-P2).
function Test-TsmTurningDimensionType {
    param([string]$Type)
    if($Type -match '(?i)frais|mill|foret|drill|ream|al[eé]soir|chanfrein'){return $false}
    return ($Type -match '(?i)tourn|turn|gorg|groov|tron[cç]onn|parting|threadturn|filetage au tour|outil [àa] fileter')
}
# Only exact, unit-bearing native occurrence geometry. No tool-name inference.
function Get-TsmNativeCamNoseRadiusMm {
    param([string]$CamParameterText)
    $values=New-Object System.Collections.Generic.List[double]
    foreach($line in ($CamParameterText -split '\r?\n')){
        if($line -notmatch '^\s*(?:RayonCoin|CornerRadius)\s*=\s*([0-9]+(?:[.,][0-9]+)?|[.,][0-9]+)\s*mm\s*$'){continue}
        $n=0.0
        if([double]::TryParse($matches[1].Replace(',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n) -and -not [double]::IsInfinity($n)){[void]$values.Add($n)}
    }
    if($values.Count -eq 0){return $null}
    foreach($n in $values){if([math]::Abs($n-$values[0]) -gt 0.001){return $null}}
    return $values[0]
}
function Get-TsmVerifiedOperationNoseRadius {
    param($Operation,$Tool,$Radius)
    if ($null -eq $Operation -or $null -eq $Tool) { return '' }
    $opNative=[string](Get-TsmProperty $Operation 'ToolElementKey')
    $toolNative=[string](Get-TsmProperty $Tool 'ElementKey')
    # A one-sided native identity must NOT fall back to T/PDM matching: doing
    # so would hide a missing P1/P2 tool occurrence behind its twin.
    if([bool]$opNative -ne [bool]$toolNative){return ''}
    if (-not (Test-TsmStrongCamToolLink -Operation $Operation -Tool $Tool)) { return '' }
    $type=[string](Get-TsmProperty $Tool 'ToolType')
    if(-not (Test-TsmTurningDimensionType $type)){return ''}
    $text=([string]$Radius).Trim()
    # The source is a TopSolid tool-function value with a declared mm unit.
    # Do not infer R from names such as TR_R0.8, T numbers or tool offsets.
    if($text -notmatch '^([-+]?(?:[0-9]+(?:[.,][0-9]+)?|[.,][0-9]+))\s*mm$'){return ''}
    $number=0.0
    if(-not [double]::TryParse($matches[1].Replace(',','.'),
        [Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number)){return ''}
    if($number -lt 0 -or [double]::IsNaN($number) -or [double]::IsInfinity($number)){return ''}
    return $number.ToString('0.######',[Globalization.CultureInfo]::GetCultureInfo('fr-FR')) + ' mm'
}

# The cutter document can lack a diameter even when its linked CAM operations
# expose one. Use that operation value ONLY after a strict native tool match.
# Disagreeing operation values are not silently averaged or replaced by a T-number guess.
function Test-TsmStrongCamToolLink {
    param($Operation,$Tool)
    $opCam=[string](Get-TsmProperty $Operation 'CamPdmId')
    $toolCam=[string](Get-TsmProperty $Tool 'CamPdmId')
    if($opCam -and $toolCam -and $opCam -ne $toolCam){return $false}
    $native=[string](Get-TsmProperty $Operation 'ToolElementKey')
    $toolNative=[string](Get-TsmProperty $Tool 'ElementKey')
    if($native -and $toolNative){return ($native -eq $toolNative)}
    $opPdm=[string](Get-TsmProperty $Operation 'ToolPdmId')
    $toolPdm=[string](Get-TsmProperty $Tool 'PdmId')
    $number=[string](Get-TsmProperty $Operation 'ToolNumber')
    $toolNumber=[string](Get-TsmProperty $Tool 'ToolNumber')
    return [bool]($opPdm -and $toolPdm -and $opPdm -eq $toolPdm -and $number -and $number -eq $toolNumber)
}
# Exact CAM occurrence machining diameter, never shank/gauge/bottom diameter.
function Get-TsmNativeCamMachiningDiameterMm {
    param([string]$CamParameterText)
    $values=New-Object System.Collections.Generic.List[double]
    foreach($line in ($CamParameterText -split '\r?\n')){
        if($line -notmatch '^\s*(?:DiamètreUsinage|MachiningDiameter)\s*=\s*([0-9]+(?:[.,][0-9]+)?|[.,][0-9]+)\s*mm\s*$'){continue}
        $n=0.0
        if([double]::TryParse($matches[1].Replace(',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n) -and $n -gt 0 -and -not [double]::IsInfinity($n)){[void]$values.Add($n)}
    }
    if($values.Count -eq 0){return $null}
    foreach($n in $values){if([math]::Abs($n-$values[0]) -gt 0.001){return $null}}
    return $values[0]
}
function Get-TsmVerifiedOperationDiameterMm {
    param([array]$LinkedOperations)
    $values=New-Object System.Collections.Generic.List[double]
    foreach($op in @($LinkedOperations)){
        $raw=Get-TsmProperty $op 'ToolDiameter'
        if($null -eq $raw -or [string]$raw -eq ''){continue}
        $n=0.0
        if(-not [double]::TryParse(([string]$raw).Replace(',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n)){continue}
        if($n -le 0 -or [double]::IsNaN($n) -or [double]::IsInfinity($n)){continue}
        [void]$values.Add($n)
    }
    if($values.Count -eq 0){return $null}
    $first=$values[0]
    foreach($n in $values){
        if([math]::Abs($n-$first) -gt [math]::Max(0.001,0.0001*$first)){return $null}
    }
    return $first
}
# Read only explicitly named feature dimensions from operation parameters.
# Tool diameter, correction diameter, generic Depth and pitch are not feature geometry.
function Get-TsmOperationHoleGeometry {
    param($Operation)
    $diameterNames=@('holediameter','diameterhole','drilledholediameter','nominalholediameter','borediameter','diametretrou','diametredutrou','diametrealesage','diametredelalesage')
    $depthNames=@('holedepth','depthofhole','drilledholedepth','boredepth','profondeurtrou','profondeurdutrou','profondeurdelalesage','profondeuralesage')
    $values=@{diameter=@();depth=@()};$sources=@{diameter=@();depth=@()}
    foreach($row in @(Get-TsmProperty $Operation 'ParameterRows')){
        if($null -eq $row){continue}
        $kind='';$name=''
        foreach($candidate in @((Get-TsmProperty $row 'SimpleName'),(Get-TsmProperty $row 'Name'),(Get-TsmProperty $row 'FullName'))){
            if(-not $candidate){continue}
            $normalized=([string]$candidate).Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}',''
            $normalized=($normalized.ToLowerInvariant() -replace '[^a-z0-9]','')
            if($diameterNames -contains $normalized){$kind='diameter';$name=[string]$candidate;break}
            if($depthNames -contains $normalized){$kind='depth';$name=[string]$candidate;break}
        }
        if(-not $kind){continue}
        # Explicit mm display required. Do not infer units from an invariant number.
        $display=[string]$row.DisplayValue
        if($display -notmatch '^\s*([0-9]+(?:[.,][0-9]+)?|[.,][0-9]+)\s*mm\s*$'){continue}
        $number=0.0
        if(-not [double]::TryParse($matches[1].Replace(',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number)){continue}
        if($number -le 0 -or [double]::IsInfinity($number) -or [double]::IsNaN($number)){continue}
        $values[$kind]+= $number;$sources[$kind]+= ($name+' = '+$display)
    }
    $d=@($values.diameter | Select-Object -Unique);$h=@($values.depth | Select-Object -Unique)
    $notes=@($sources.diameter+$sources.depth | Select-Object -Unique)
    if($d.Count -gt 1){$notes+= 'Diamètres multiples : non résolu'}
    if($h.Count -gt 1){$notes+= 'Profondeurs multiples : non résolu'}
    return [pscustomobject]@{DiameterMm=$(if($d.Count -eq 1){$d[0]});DepthMm=$(if($h.Count -eq 1){$h[0]});Source=($notes -join ' ; ')}
}
function New-TsmStructuredCamExports {
    param([Parameter(Mandatory=$true)]$Data, [Parameter(Mandatory=$true)][string]$OutputRoot, [array]$GeometryRows=@(), [switch]$RowsOnly)
    if (-not (Test-Path -LiteralPath $OutputRoot -PathType Container)) { throw 'CAM export folder is missing' }
    $tools = @($Data.Tools); $ops = @($Data.Operations)
    $toolSequence = @(Get-GammeToolSequence -Operations $ops -Tools $tools)
    $turningNoseByToolIndex = @{}
    $diameterByToolIndex = @{}
    $funcRows = New-Object System.Collections.ArrayList
    $toolRows = New-Object System.Collections.ArrayList
    $opRows = New-Object System.Collections.ArrayList
    $parameterRows = New-Object System.Collections.ArrayList
    $mountParamRows = New-Object System.Collections.ArrayList
    $componentParamRows = New-Object System.Collections.ArrayList
    $camParamRows = New-Object System.Collections.ArrayList
    $docRows = New-Object System.Collections.ArrayList
    foreach ($entry in $toolSequence) {
        $toolIndex = [int]$entry.Index
        $tool = $tools[$toolIndex]
        $functions = @(Get-TsmFunctionRows $tool)
        # Generic 'Complete Tool' CAM types can also contain turning inserts.
        # Extract only explicitly named values for any tool; never infer geometry.
        $turning = Get-TsmTurningValues -Tool $tool -FunctionRows $functions
        $nose=if($turning){[string]$turning.RayonBec}else{''}
        if((Test-TsmTurningDimensionType ([string]$tool.ToolType)) -and -not $nose){
            $nativeNose=Get-TsmNativeCamNoseRadiusMm ([string](Get-TsmProperty $tool 'CamParameterText'))
            if($null -ne $nativeNose){$nose=$nativeNose.ToString('0.######',[Globalization.CultureInfo]::GetCultureInfo('fr-FR'))+' mm'}
        }
        $turningNoseByToolIndex[[string]$toolIndex]=$nose
        foreach ($f in $functions) { [void]$funcRows.Add($f) }
        foreach ($f in @(Get-TsmComponentParameterRows $tool)) { [void]$componentParamRows.Add($f) }
        $nativeDiameter=Get-TsmNativeCamMachiningDiameterMm ([string](Get-TsmProperty $tool 'CamParameterText'))
        $toolDiameter=if($null -ne $nativeDiameter){$nativeDiameter}else{$tool.DiameterMm}
        $diameterSource=''
        $hasDiameter=$false
        $asNumber=0.0
        if($null -ne $toolDiameter -and [double]::TryParse(([string]$toolDiameter).Replace(',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$asNumber)){
            $hasDiameter=($asNumber -gt 0 -and -not [double]::IsNaN($asNumber) -and -not [double]::IsInfinity($asNumber))
        }
        if($hasDiameter){$diameterSource=if($null -ne $nativeDiameter){'CAM natif'}else{'PDM'}}
        elseif([string]$tool.ToolType -match '(?i)frais|mill|foret|drill|ream|al[eé]soir|chanfrein|boring|per[cç]age'){
            $linked=@($ops | Where-Object { (Get-GammeMatchingToolIndex -Operation $_ -Tools $tools) -eq $toolIndex -and (Test-TsmStrongCamToolLink $_ $tool) })
            $verified=Get-TsmVerifiedOperationDiameterMm -LinkedOperations $linked
            if($null -ne $verified){$toolDiameter=$verified;$diameterSource='CAM lie'}
        }
        $diameterByToolIndex[[string]$toolIndex]=$toolDiameter
        $thumb = ''
        $preview = Join-Path (Join-Path $OutputRoot 'thumbs') ('tool-{0:D3}.png' -f ($toolIndex+1))
        if (Test-Path -LiteralPath $preview -PathType Leaf) { $thumb = 'thumbs/tool-{0:D3}.png' -f ($toolIndex+1) }
        [void]$toolRows.Add([pscustomobject][ordered]@{
            PremierAppel=$entry.FirstOperation; T=$tool.ToolNumber; Outil=$tool.PdmName; OutilMonte=$tool.MountedName; PdmId=$tool.PdmId
            Fabricant=$tool.Manufacturer; Reference=$tool.PartNumber; ReferenceFabricant=$tool.ManufacturerPartNumber
            ReferenceComplementaire=[string](Get-TsmProperty $tool 'ComplementaryPartNumber')
            Type=$tool.ToolType; Role=$tool.Role; Description=$tool.Description
            DiametreMm=$toolDiameter; DiametreSource=$diameterSource; LongueurCoupeMm=$tool.CutLengthMm; RayonMm=$tool.RadiusMm
            Dents=$tool.Teeth; QueueMm=$tool.ShankMm; Systeme=$tool.ToolingSystem
            TailleSystemeMm=(Get-TsmFunctionNumber $functions 'ToolingSystemSize')
            MatiereCoupe=(Get-TsmFunctionValue $functions 'CuttingToolMaterialCategory')
            LongueurGoujureMm=(Get-TsmFunctionNumber $functions 'FluteLength')
            ProfondeurPercageMm=(Get-TsmFunctionNumber $functions 'DepthDrilling')
            AnglePointeDeg=(Get-TsmFunctionNumber $functions 'TipAngle')
            ArrosageInterne=(Get-TsmFunctionValue $functions 'CoolantNozzle')
            SensGauche=(Get-TsmFunctionValue $functions 'LeftHand')
            OffsetTipMm=(Get-TsmToolOffset $functions 'Tip'); OffsetTopMm=(Get-TsmToolOffset $functions 'Top')
            NombreOperations=$tool.OperationCount; OperationsLiees=$tool.Operations; Programmes=$tool.Programs; Cam=$tool.CamDocuments
            Plaquette=$(if($turning){$turning.Plaquette}else{''})
            PorteOutil=$(if($turning){$turning.PorteOutil}else{''})
            RayonBec=$nose
            AngleAttaque=$(if($turning){$turning.AngleAttaque}else{''})
            AngleDepouille=$(if($turning){$turning.AngleDepouille}else{''})
            AngleInclinaison=$(if($turning){$turning.AngleInclinaison}else{''})
            AnglePointeTournage=$(if($turning){$turning.AnglePointe}else{''})
            Sens=$(if($turning){$turning.Sens}else{''})
            Orientation=$(if($turning){$turning.Orientation}else{''})
            Sortie=$(if($turning){$turning.Sortie}else{''})
            CorrecteurX=$(if($turning){$turning.CorrecteurX}else{''})
            CorrecteurZ=$(if($turning){$turning.CorrecteurZ}else{''})
            LongueurArete=$(if($turning){$turning.LongueurArete}else{''})
            EpaisseurPlaquette=$(if($turning){$turning.EpaisseurPlaquette}else{''})
            DetailsTournage=$(if($turning){$turning.DetailsTournage}else{''})
            SourcesTournage=$(if($turning){$turning.SourcesTournage}else{''})
            TexteComposants=[string](Get-TsmProperty $tool 'ComponentToolText')
            NativeMetadata=(Get-TsmProperty $tool 'NativeMetadata'); CamParameterRows=@(Get-TsmProperty $tool 'CamParameterRows')
            Apercu=$thumb; Assemblage=$tool.AssemblyText; ImageOutil=''
        })
        if($RowsOnly){$toolRows[$toolRows.Count-1] | Add-Member NoteProperty WorkshopAsset ('tool-{0:D3}' -f ($toolIndex+1))}
        $mountedParameters=[string](Get-TsmProperty $tool 'CamParameterText')
        $nativeRows=@(Get-TsmProperty $tool 'CamParameterRows' | Where-Object {$null -ne $_})
        if($nativeRows.Count){
            foreach($p in $nativeRows){
                [void]$mountParamRows.Add([pscustomobject]@{
                    T=$tool.ToolNumber;PdmId=$tool.PdmId;Outil=$tool.PdmName
                    Parametre=$p.Name;NomNatif=$p.FullName;Type=$p.ParameterType;ValeurTopSolid=$p.DisplayValue
                    ValeurInvariante=$p.InvariantValue;ErreurLecture=(@($p.ReadErrors) -join ' ; ')
                })
            }
        }else{
            foreach($line in ($mountedParameters -split '\r?\n')){
                if($line -match '^\s*(.*?)\s*=\s*(.*?)\s*$'){
                    [void]$mountParamRows.Add([pscustomobject]@{T=$tool.ToolNumber;PdmId=$tool.PdmId;Outil=$tool.PdmName;Parametre=$matches[1].Trim();ValeurTopSolid=$matches[2].Trim()})
                }
            }
        }
        $plain = [string](Get-TsmProperty $tool 'PdmParameterText')
        foreach ($line in ($plain -split '\r?\n')) {
            if ($line -match '^\s*(.*?)\s{2,}([A-Za-z][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') {
                [void]$parameterRows.Add([pscustomobject][ordered]@{
                    T=$tool.ToolNumber; PdmId=$tool.PdmId; Outil=$tool.PdmName
                    Parametre=$matches[1].Trim(); Type=$matches[2]; ValeurTopSolid=$matches[3].Trim()
                })
            }
        }
    }
    # Workshop tool ordering is numeric; CAM operation order remains untouched.
    $toolRows = @($toolRows | Sort-Object `
        @{Expression={ Get-TsmNumericToolSortKey (Get-TsmProperty $_ 'T') }}, `
        @{Expression={ [string](Get-TsmProperty $_ 'T') }})
    $exportOrder = 0
    foreach ($op in $ops) {
        $exportOrder++
        $matchedIndex = Get-GammeMatchingToolIndex -Operation $op -Tools $tools
        $matched = if ($matchedIndex -ge 0) { $tools[$matchedIndex] } else { $null }
        $status = if ($null -eq $matched) { 'Non associe / ambigu' } else { 'PDM confirme' }
        $operationDiameter=$op.ToolDiameter
        $operationNose = ''
        $operationType=[string]$op.ToolType
        $correctionDiameter=$op.DiametreCorrection
        $correctionRadius=Get-TsmProperty $op 'RayonCorrection'
        foreach($readbackName in @('CorrectionReadback','RadiusCorrectionReadback')){
            $rb=Get-TsmProperty $op $readbackName
            if($rb -and $rb.Status -eq 'Resolved' -and $rb.UnitType -eq 'Length' -and $null -ne $rb.NumericMm){
                if($readbackName -eq 'CorrectionReadback'){$correctionDiameter=[double]$rb.NumericMm}else{$correctionRadius=[double]$rb.NumericMm}
            }
        }
        if($null -ne $matched){
            if(([bool](Get-TsmProperty $op 'ToolElementKey') -eq [bool](Get-TsmProperty $matched 'ElementKey')) -and (Test-TsmStrongCamToolLink $op $matched) -and $diameterByToolIndex.ContainsKey([string]$matchedIndex) -and $null -ne $diameterByToolIndex[[string]$matchedIndex]){$operationDiameter=$diameterByToolIndex[[string]$matchedIndex]}
            $operationNose = Get-TsmVerifiedOperationNoseRadius -Operation $op -Tool $matched -Radius $turningNoseByToolIndex[[string]$matchedIndex]
            if($matched.ToolType -and (Test-TsmStrongCamToolLink $op $matched)){$operationType=[string]$matched.ToolType}
        }
        $operationPreview = ''
        if ($matchedIndex -ge 0) {
            $possiblePreview = 'thumbs/tool-{0:D3}.png' -f ($matchedIndex+1)
            if (Test-Path -LiteralPath (Join-Path $OutputRoot ($possiblePreview -replace '/', [IO.Path]::DirectorySeparatorChar)) -PathType Leaf) { $operationPreview = $possiblePreview }
        }
        # Use CAM's actual description rather than generic TaskOperation names.
        $operationName = [string]$op.Description
        if ([string]::IsNullOrWhiteSpace($operationName)) { $operationName = [string]$op.Name }
        $hole=Get-TsmOperationHoleGeometry $op
        [void]$opRows.Add([pscustomobject][ordered]@{
            OrdreExport=$exportOrder; Phase=(Get-GammePhase $op); CAM=$op.CamDocument; Programme=$op.Program
            Index=$op.Index; Operation=$operationName; Description=$op.Description; Piece=$op.Part; WCS=$op.WCS
            T=$op.ToolNumber; Outil=$op.ToolPdm; PdmId=$op.ToolPdmId; LiaisonOutil=$status
            Fabricant=$(if($matched){$matched.Manufacturer}else{''})
            Reference=$(if($matched){$matched.PartNumber}else{''})
            ReferenceFabricant=$(if($matched){$matched.ManufacturerPartNumber}else{''})
            TypeOutil=$operationType; DiametreMm=$operationDiameter; RayonBec=$operationNose; DiametreTrouMm=$hole.DiameterMm; ProfondeurTrouMm=$hole.DepthMm; SourceGeometrieTrou=$hole.Source
            VcMMin=$op.Vc; RPM=$op.RPM; VfMmMin=$op.Vf; FMmRev=$op.F; FzMm=$op.Fz
            ApMm=$op.Ap; AeMm=$op.Ae; Passes=$op.Passes; Arrosage=$op.Coolant
            SensUsinage=$op.SensUsinage;MethodeCompensation=$op.MethodeCompensation
            DiametreCorrection=$correctionDiameter;RayonCorrection=$correctionRadius;CodeCompensation=$op.CodeCompensation
            TrajectoireSansRaccord=$op.TrajectoireSansRaccord;TechnologieSources=$op.TechnologieSources
            EtatAJour=$op.UpToDate; Brut=$op.Stock; ApercuOutil=$operationPreview; ImageOutil=''
        })
        if($RowsOnly){$opRows[$opRows.Count-1] | Add-Member NoteProperty NativePointUsage (Get-TsmProperty $op 'NativePointUsage');$asset=if($null -ne $matched -and (Test-TsmStrongCamToolLink $op $matched)){'tool-{0:D3}' -f ($matchedIndex+1)}else{''};$opRows[$opRows.Count-1] | Add-Member NoteProperty WorkshopAsset $asset;$opRows[$opRows.Count-1] | Add-Member NoteProperty OffsetParameterEvidence @(Get-TsmProperty $op 'OffsetParameterEvidence' | Where-Object {$_});$opRows[$opRows.Count-1] | Add-Member NoteProperty WorkshopWarnings (@(Get-GammeStatusWarnings $op) -join '; ')}
        foreach ($line in (([string]$op.Parameters) -split '\r?\n')) {
            if ($line -match '^\s*(.*?)\s+=\s*(.*?)\s*$') {
                [void]$camParamRows.Add([pscustomobject][ordered]@{
                    CAM=$op.CamDocument; Index=$op.Index; Programme=$op.Program; T=$op.ToolNumber
                    Operation=$op.Description; Parametre=$matches[1].Trim(); ValeurTopSolid=$matches[2].Trim()
                })
            }
        }
    }
    foreach ($doc in @($Data.Documents)) {
        [void]$docRows.Add([pscustomobject][ordered]@{
            CAM=$doc.Name; Machine=$doc.Machine; Piece=(@($doc.Parts) -join ', ')
            Origines=(@($doc.WCS) -join ', '); Chemin=$doc.Path; PdmId=$doc.PdmId
        })
    }
    if($RowsOnly){return [pscustomobject]@{Files=@();Operations=$opRows.Count;Tools=$toolRows.Count;FunctionParameters=$funcRows.Count;ToolRows=@($toolRows);OperationRows=@($opRows)}}
    # Fixed headers even when the source contains no rows, for template compatibility.
    $schemas = [ordered]@{
        'Operations' = @('OrdreExport','Phase','CAM','Programme','Index','Operation','Description','Piece','WCS','T','Outil','PdmId','LiaisonOutil','Fabricant','Reference','ReferenceFabricant','TypeOutil','DiametreMm','RayonBec','DiametreTrouMm','ProfondeurTrouMm','SourceGeometrieTrou','VcMMin','RPM','VfMmMin','FMmRev','FzMm','ApMm','AeMm','Passes','Arrosage','SensUsinage','MethodeCompensation','DiametreCorrection','RayonCorrection','CodeCompensation','TrajectoireSansRaccord','TechnologieSources','EtatAJour','Brut','ApercuOutil','ImageOutil')
        'Outils' = @('PremierAppel','T','Outil','OutilMonte','PdmId','Fabricant','Reference','ReferenceFabricant','ReferenceComplementaire','Type','Role','Description','DiametreMm','DiametreSource','LongueurCoupeMm','RayonMm','Dents','QueueMm','Systeme','TailleSystemeMm','MatiereCoupe','LongueurGoujureMm','ProfondeurPercageMm','AnglePointeDeg','ArrosageInterne','SensGauche','OffsetTipMm','OffsetTopMm','NombreOperations','Programmes','Cam','Plaquette','PorteOutil','RayonBec','AngleAttaque','AngleDepouille','AngleInclinaison','AnglePointeTournage','Sens','Orientation','Sortie','CorrecteurX','CorrecteurZ','LongueurArete','EpaisseurPlaquette','DetailsTournage','SourcesTournage','TexteComposants','Apercu','Assemblage','ImageOutil')
        'Fonctions' = @('T','PdmId','Outil','Fabricant','Reference','ReferenceFabricant','Fonction','Occurrence','Definition','DefinitionPdm','DefinitionPdmId','Composant','Parametre','Type','ValeurTopSolid','ValeurNumerique','Unite')
        'Parametres outil' = @('T','PdmId','Outil','Parametre','Type','ValeurTopSolid')
        'Parametres montage CAM' = @('T','PdmId','Outil','Parametre','NomNatif','Type','ValeurTopSolid','ValeurInvariante','ErreurLecture')
        'Parametres composants' = @('T','Outil','Composant','Parametre','Type','ValeurTopSolid')
        'Parametres CAM' = @('CAM','Index','Programme','T','Operation','Parametre','ValeurTopSolid')
        'Documents CAM' = @('CAM','Machine','Piece','Origines','Chemin','PdmId')
    }
    $rowsBySheet = @{
        Operations=@($opRows); Outils=@($toolRows); Fonctions=@($funcRows)
        'Parametres outil'=@($parameterRows); 'Parametres montage CAM'=@($mountParamRows); 'Parametres composants'=@($componentParamRows); 'Parametres CAM'=@($camParamRows); 'Documents CAM'=@($docRows)
    }
    $sheets = [ordered]@{}; $files = New-Object System.Collections.ArrayList
    foreach ($name in $schemas.Keys) {
        $rows = @($rowsBySheet[$name]); $columns = @($schemas[$name])
        $sheets[$name] = [pscustomobject]@{ Columns = $columns; Rows = $rows }
        $file = 'topsolid-' + ($name.ToLowerInvariant() -replace ' ','-') + '.csv'
        # Export a header-only CSV too, so an empty dataset can still be mapped to a template.
        if ($rows.Count -gt 0) {
            [void](Export-TsmStructuredCsv -Rows $rows -Path (Join-Path $OutputRoot $file))
        } else {
            $header = ($columns | ForEach-Object { '"' + ($_ -replace '"','""') + '"' }) -join ';'
            [IO.File]::WriteAllText((Join-Path $OutputRoot $file), ($header + "`r`n"), [Text.Encoding]::UTF8)
        }
        [void]$files.Add($file)
    }
    if($GeometryRows.Count -gt 0){
        $sheets['Apercus 3D']=[pscustomobject]@{Columns=@('Categorie','Document','Portee','Etat','Detail','STEP','Apercu','ImageOutil');Rows=@($GeometryRows)}
    }
    $xlsxPath = Join-Path $OutputRoot 'TopSolid-CAM-Donnees.xlsx'
    [void](Export-TsmXlsx -Sheets $sheets -Path $xlsxPath -ImageRoot $OutputRoot)
    [void]$files.Add('TopSolid-CAM-Donnees.xlsx')
    return [pscustomobject]@{ Files=@($files); Operations=$opRows.Count; Tools=$toolRows.Count; FunctionParameters=$funcRows.Count; ToolRows=@($toolRows); OperationRows=@($opRows) }
}
