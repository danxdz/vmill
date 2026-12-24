# Portable CAM workshop reports. Windows PowerShell 5.1 + built-in .NET only.
# Accepts an already-collected CAM snapshot; never changes TopSolid/PDM data.

function ConvertTo-GammeHtml {
    param($Value)
    if ($null -eq $Value) { return '' }
    return [System.Net.WebUtility]::HtmlEncode([string]$Value)
}

function Get-GammePhase {
    param($Operation)
    # Never infer an OP10/OP20 phase from an L1000/L2000 number.
    foreach ($source in @([string]$Operation.Program, [string]$Operation.CamDocument, [string]$Operation.Description)) {
        if ($source -match '(?i)(?<![A-Z0-9])OP[\s._-]*([0-9]{1,3})(?![0-9])') {
            return ('OP{0:D2}' -f [int]$matches[1])
        }
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Operation.Program)) {
        return ('Programme : ' + [string]$Operation.Program)
    }
    return 'Phase non renseignée'
}

function Get-GammeMatchingToolIndex {
    param($Operation, [array]$Tools)
    $matchesFound = @()
    $nativeId = [string]$Operation.ToolElementKey
    $camId = [string]$Operation.CamPdmId
    if($nativeId){
        # Strongest evidence: TopSolid tool element from this CAM operation.
        # Never fall back to the same T, a matching name, or a PDM reference.
        $matchesFound = @($Tools | Where-Object {
            ([string]$_.ElementKey -eq $nativeId) -and
            (-not $camId -or ([string]$_.CamPdmId -eq $camId))
        })
        if($matchesFound.Count -ne 1){return -1}
    } else {
    $pdmId = [string]$Operation.ToolPdmId
    $pdmName = [string]$Operation.ToolPdm
    if (-not [string]::IsNullOrWhiteSpace($pdmId)) {
        # A known but unmatched PDM ID MUST NOT fall back to a shared T number.
        $matchesFound = @($Tools | Where-Object {
            $_.PdmId -and ([string]$_.PdmId -eq $pdmId) -and
            (-not $Operation.ToolNumber -or ([string]$_.ToolNumber -eq [string]$Operation.ToolNumber))
        })
    } elseif (-not [string]::IsNullOrWhiteSpace($pdmName)) {
        $matchesFound = @($Tools | Where-Object {
            $_.ToolNumber -and ([string]$_.ToolNumber -eq [string]$Operation.ToolNumber) -and
            $_.PdmName -and ([string]$_.PdmName -eq $pdmName)
        })
    } else {
        $matchesFound = @($Tools | Where-Object {
            $_.ToolNumber -and ([string]$_.ToolNumber -eq [string]$Operation.ToolNumber)
        })
    }
    }
    if ($matchesFound.Count -ne 1) { return -1 }
    for ($i = 0; $i -lt $Tools.Count; $i++) {
        if ([object]::ReferenceEquals($Tools[$i], $matchesFound[0])) { return $i }
    }
    # A freshly materialized snapshot may break reference equality; use the
    # exact TopSolid element key before trying any PDM fallback.
    if($nativeId){
        for ($i=0;$i -lt $Tools.Count;$i++) {
            if(([string]$Tools[$i].ElementKey -eq $nativeId) -and
               (-not $camId -or ([string]$Tools[$i].CamPdmId -eq $camId))){return $i}
        }
        return -1
    }
    # Value-object snapshots can be re-created by a pipeline; require a unique PDM ID.
    if ($matchesFound[0].PdmId) {
        for ($i = 0; $i -lt $Tools.Count; $i++) {
            if ([string]$Tools[$i].PdmId -eq [string]$matchesFound[0].PdmId -and
                [string]$Tools[$i].ToolNumber -eq [string]$matchesFound[0].ToolNumber -and
                (-not $camId -or -not $Tools[$i].CamPdmId -or [string]$Tools[$i].CamPdmId -eq $camId)) { return $i }
        }
    }
    return -1
}

# CAM is captured in the order returned by TopSolid GetOperations(). Do not sort
# by tool number, WCS, or operation label: those are NOT chronological keys.
# Unknown/ambiguous tool links remain at the end, with no invented first-call rank.
function Get-GammeToolSequence {
    param([array]$Operations, [array]$Tools)
    $result = New-Object System.Collections.ArrayList
    $seen = @{}
    for ($position=0; $position -lt $Operations.Count; $position++) {
        $toolIndex = Get-GammeMatchingToolIndex -Operation $Operations[$position] -Tools $Tools
        if ($toolIndex -ge 0 -and -not $seen.ContainsKey($toolIndex)) {
            $seen[$toolIndex] = $true
            [void]$result.Add([pscustomobject]@{ Index=$toolIndex; FirstOperation=($position+1) })
        }
    }
    for ($i=0; $i -lt $Tools.Count; $i++) {
        if (-not $seen.ContainsKey($i)) {
            [void]$result.Add([pscustomobject]@{ Index=$i; FirstOperation=$null })
        }
    }
    return @($result)
}

# Keep contiguous phase runs rather than globally regrouping disjoint operations.
# Adjacent CAM documents in the same OP phase share ONE phase header.
function Get-GammePhaseRuns {
    param([array]$Operations)
    $runs = New-Object System.Collections.ArrayList
    $current = $null
    foreach ($op in $Operations) {
        $phase = Get-GammePhase $op
        if ($null -eq $current -or $current.Name -cne $phase) {
            $current = [pscustomobject]@{ Name=$phase; Group=(New-Object System.Collections.ArrayList) }
            [void]$runs.Add($current)
        }
        [void]$current.Group.Add($op)
    }
    return @($runs)
}

# A WCS revisited later is a NEW sequential run, not a merge with its earlier
# operations. CAM/program changes also split runs without repeating phase headers.
function Get-GammeWcsRuns {
    param([array]$Operations)
    $runs = New-Object System.Collections.ArrayList
    $current = $null
    foreach ($op in $Operations) {
        $wcs = [string]$op.WCS
        $cam = [string]$op.CamDocument
        $program = [string]$op.Program
        if ($null -eq $current -or $current.WCS -cne $wcs -or $current.CAM -cne $cam -or $current.Program -cne $program) {
            $current = [pscustomobject]@{ WCS=$wcs; CAM=$cam; Program=$program; Group=(New-Object System.Collections.ArrayList) }
            [void]$runs.Add($current)
        }
        [void]$current.Group.Add($op)
    }
    return @($runs)
}

# Hide unknown geometry rather than emitting misleading "Ø mm" / "Lc mm".
# Zero is kept only when explicitly supplied by TopSolid.
function Format-GammeToolSpec {
    param([string]$Label, $Value, [string]$Unit = '')
    if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) { return '' }
    $unitHtml = if ([string]::IsNullOrWhiteSpace($Unit)) { '' } else { ' ' + (ConvertTo-GammeHtml $Unit) }
    return '<span class="tool-spec"><small>' + (ConvertTo-GammeHtml $Label) + '</small><strong>' + (ConvertTo-GammeHtml $Value) + $unitHtml + '</strong></span>'
}

# Professional compact, print-friendly workshop reports.  HTML, CSS and JS
# are fully offline and require no browser framework or external dependencies.
function Get-GammeShortDescription {
    param($Value)
    $name = [string]$Value
    # Native TopSolid labels sometimes repeat the operation number in [12: ...].
    # The original label is still preserved in CSV / XLSX and in the row title.
    if ($name -match '^\s*\[\s*\d+\s*:\s*(.*?)\s*\]\s*$') { return $matches[1].Trim() }
    return $name
}

function Get-GammeStatusWarnings {
    param($Operation)
    $warnings = @()
    if ([string]::IsNullOrWhiteSpace([string]$Operation.ToolNumber)) { $warnings += 'T manquant' }
    if ([string]::IsNullOrWhiteSpace([string]$Operation.WCS)) { $warnings += 'WCS manquant' }
    if ($null -eq $Operation.Vc -and $null -eq $Operation.RPM) { $warnings += 'Vitesse manquante' }
    if ($null -eq $Operation.Vf -and $null -eq $Operation.F -and $null -eq $Operation.Fz) { $warnings += 'Avance manquante' }
    $isCurrent = ([string]$Operation.UpToDate).Trim().ToLowerInvariant() -in @('true','yes','oui','1')
    if (-not $isCurrent) { $warnings += 'État à confirmer' }
    return @($warnings)
}

function New-PortableCamGamme {
    param(
        [Parameter(Mandatory=$true)]$Data,
        [Parameter(Mandatory=$true)][string]$OutputRoot
    )
    if (-not (Test-Path -LiteralPath $OutputRoot -PathType Container)) {
        throw "CAM export output folder does not exist: $OutputRoot"
    }
    $tools = @($Data.Tools)
    $operations = @($Data.Operations)
    $escape = { param($v) ConvertTo-GammeHtml $v }
    $generated = Get-Date -Format 'yyyy-MM-dd HH:mm'
    $rootName = [string]$Data.Project
    $machines = @($Data.Machines) -join ', '
    $parts = @($Data.Parts) -join ', '

    # Export-CamCombinedCatalog creates thumbs/tool-001.png etc. in $tools order.
    $thumbByIndex = @{}
    for ($i=0; $i -lt $tools.Count; $i++) {
        $file = 'tool-{0:D3}.png' -f ($i+1)
        if (Test-Path -LiteralPath (Join-Path (Join-Path $OutputRoot 'thumbs') $file) -PathType Leaf) {
            $thumbByIndex[$i] = 'thumbs/' + $file
        }
    }

    $phases = @(Get-GammePhaseRuns -Operations $operations)
    $toolSequence = @(Get-GammeToolSequence -Operations $operations -Tools $tools)
    $reportRows = New-Object System.Text.StringBuilder
    $csvOps = New-Object System.Collections.ArrayList
    $warningCount = 0
    $exportOrder = 0
    foreach ($phaseGroup in $phases) {
        $phaseOps = @($phaseGroup.Group)
        $phase = [string]$phaseGroup.Name
        $phaseWcs = @($phaseOps | ForEach-Object { [string]$_.WCS } | Where-Object { $_ } | Select-Object -Unique)
        $phaseTools = @($phaseOps | ForEach-Object { [string]$_.ToolNumber } | Where-Object { $_ } | Select-Object -Unique)
        $phasePrograms = @($phaseOps | ForEach-Object { [string]$_.Program } | Where-Object { $_ } | Select-Object -Unique)
        $phaseCams = @($phaseOps | ForEach-Object { [string]$_.CamDocument } | Where-Object { $_ } | Select-Object -Unique)
        $phaseWarningCount = 0
        foreach ($op in $phaseOps) {
            if (@(Get-GammeStatusWarnings $op).Count -gt 0) { $phaseWarningCount++ }
        }
        $warningCount += $phaseWarningCount
        [void]$reportRows.AppendLine('<section class="phase">')
        [void]$reportRows.AppendLine('<div class="phase-top"><div><span class="eyebrow">GAMME D''USINAGE</span><h2>' + (& $escape $phase) + '</h2></div><div class="phase-metrics"><span><b>' + $phaseOps.Count + '</b> opérations</span><span><b>' + $phaseTools.Count + '</b> outils T</span><span><b>' + $phaseWcs.Count + '</b> origines</span><span class="metric-check"><b>' + $phaseWarningCount + '</b> à vérifier</span></div></div>')
        if ($phasePrograms.Count -gt 0 -or $phaseCams.Count -gt 0) {
            $programName = @($phasePrograms | ForEach-Object { & $escape $_ }) -join ', '
            $camName = @($phaseCams | ForEach-Object { & $escape $_ }) -join ', '
            [void]$reportRows.AppendLine('<div class="phase-context"><b>Programme</b> ' + $programName + ' <span class="separator">·</span> <b>CAM</b> ' + $camName + '</div>')
        }
        # WCS rows are subdivisions of the SAME phase, not duplicate phase sheets.
        $wcsGroups = @(Get-GammeWcsRuns -Operations $phaseOps)
        foreach ($wcsGroup in $wcsGroups) {
            $wcsOps = @($wcsGroup.Group)
            $first = $wcsOps[0]
            $wcsLabel = if ([string]::IsNullOrWhiteSpace([string]$first.WCS)) { 'Origine non renseignée' } else { 'Origine / WCS ' + [string]$first.WCS }
            # In a phase spanning multiple programs/CAM documents, label only
            # the changing context to make each WCS run unambiguous.
            if ($phasePrograms.Count -gt 1 -and -not [string]::IsNullOrWhiteSpace([string]$first.Program)) { $wcsLabel += ' · ' + [string]$first.Program }
            if ($phaseCams.Count -gt 1 -and -not [string]::IsNullOrWhiteSpace([string]$first.CamDocument)) { $wcsLabel += ' · ' + [string]$first.CamDocument }
            [void]$reportRows.AppendLine('<div class="wcs-band"><strong>' + (& $escape $wcsLabel) + '</strong><span>' + $wcsOps.Count + ' opérations</span></div>')
            [void]$reportRows.AppendLine('<table class="op-table"><thead><tr><th class="num">N°</th><th>Opération</th><th>Outil</th><th class="num">Ø</th><th class="num">Vc</th><th class="num">n</th><th class="num">Vf</th><th class="num">F/tr</th><th class="num">fz/dent</th><th class="num">ap / ae</th><th>Arros.</th><th>Contrôle</th></tr></thead><tbody>')
            foreach ($op in $wcsOps) {
                $exportOrder++
                $toolIndex = Get-GammeMatchingToolIndex -Operation $op -Tools $tools
                $preview = ''
                $matchedTool = $null
                if ($toolIndex -ge 0) {
                    $matchedTool = $tools[$toolIndex]
                    if ($thumbByIndex.ContainsKey($toolIndex)) {
                        $preview = '<img class="thumb-sm" src="' + $thumbByIndex[$toolIndex] + '" alt="Aperçu PDM">'
                    }
                }
                $warnings = @(Get-GammeStatusWarnings $op)
                $status = if ($warnings.Count -gt 0) { $warnings -join ' ; ' } else { 'À confirmer avant usinage' }
                $statusBadge = if ($warnings.Count -gt 0) { '<span class="status warn">À vérifier</span>' } else { '<span class="status neutral">À confirmer</span>' }
                $toolText = if ([string]::IsNullOrWhiteSpace([string]$op.ToolNumber)) { 'T —' } else { 'T' + ([string]$op.ToolNumber -replace '^(?i)T\s*','') }
                $shortName = Get-GammeShortDescription $op.Description
                $opDetails = @()
                if (-not [string]::IsNullOrWhiteSpace([string]$op.Part)) { $opDetails += '<span><b>Pièce</b> ' + (& $escape $op.Part) + '</span>' }
                if (-not [string]::IsNullOrWhiteSpace([string]$op.Coolant)) { $opDetails += '<span><b>Arrosage</b> ' + (& $escape $op.Coolant) + '</span>' }
                if ($null -ne $op.Passes -and [string]$op.Passes -ne '') { $opDetails += '<span><b>Passes</b> ' + (& $escape $op.Passes) + '</span>' }
                if ($matchedTool) {
                    $references = @([string]$matchedTool.Manufacturer, [string]$matchedTool.ManufacturerPartNumber, [string]$matchedTool.PartNumber) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
                    if ($references.Count -gt 0) { $opDetails += '<span><b>Fabricant / Réf.</b> ' + ((@($references | ForEach-Object { & $escape $_ })) -join ' · ') + '</span>' }
                }
                if ($warnings.Count -gt 0) { $opDetails += '<span class="detail-warn"><b>Contrôles</b> ' + (& $escape $status) + '</span>' }
                $detailsHtml = if ($opDetails.Count -gt 0) { '<details class="op-details"><summary>Voir détails</summary><div>' + ($opDetails -join '') + '</div></details>' } else { '' }
                $toolDesc = if (-not [string]::IsNullOrWhiteSpace([string]$op.ToolPdm)) { '<small>' + (& $escape $op.ToolPdm) + '</small>' } else { '' }
                $apAe = (& $escape $op.Ap) + ' / ' + (& $escape $op.Ae)
                [void]$reportRows.AppendLine(('<tr><td class="num"><b>{0}</b></td><td class="opname" title="{1}"><b>{2}</b>{3}</td><td><div class="tool-cell">{4}<div><strong>{5}</strong>{6}</div></div></td><td class="num">{7}</td><td class="num">{8}</td><td class="num">{9}</td><td class="num">{10}</td><td class="num">{11}</td><td class="num">{12}</td><td class="num">{13}</td><td>{14}</td><td>{15}</td></tr>' -f
                    (& $escape $op.Index), (& $escape $op.Description), (& $escape $shortName), $detailsHtml, $preview, (& $escape $toolText), $toolDesc,
                    (& $escape $op.ToolDiameter), (& $escape $op.Vc), (& $escape $op.RPM), (& $escape $op.Vf), (& $escape $op.F), (& $escape $op.Fz), $apAe, (& $escape $op.Coolant), $statusBadge))
                [void]$csvOps.Add([pscustomobject]@{
                    OrdreExport=$exportOrder; Phase=$phase; CAM=$op.CamDocument; Programme=$op.Program; Index=$op.Index; Operation=$op.Description
                    Piece=$op.Part; WCS=$op.WCS; T=$op.ToolNumber; Outil=$op.ToolPdm; DiametreMm=$op.ToolDiameter
                    VcMMin=$op.Vc; RPM=$op.RPM; VfMmMin=$op.Vf; FMmRev=$op.F; FzMm=$op.Fz; ApMm=$op.Ap; AeMm=$op.Ae
                    Arrosage=$op.Coolant; Verification=$status
                })
            }
            [void]$reportRows.AppendLine('</tbody></table>')
        }
        [void]$reportRows.AppendLine('</section>')
    }
    if ($phases.Count -eq 0) { [void]$reportRows.AppendLine('<p>Aucune opération CAM dans cet export.</p>') }

    $toolRows = New-Object System.Text.StringBuilder
    $toolCards = New-Object System.Text.StringBuilder
    $csvTools = New-Object System.Collections.ArrayList
    $toolsWithReferences = 0
    $toolsWithPreview = 0
    foreach ($entry in $toolSequence) {
        $i = [int]$entry.Index
        $tool = $tools[$i]
        $hasPreview = $thumbByIndex.ContainsKey($i)
        $preview = '<span class="none">Sans aperçu</span>'
        if ($hasPreview) {
            $toolsWithPreview++
            $preview = '<img class="tool-thumb" src="' + $thumbByIndex[$i] + '" alt="Aperçu outil PDM" loading="lazy">'
        }
        $t = if ([string]::IsNullOrWhiteSpace([string]$tool.ToolNumber)) { 'T —' } else { 'T' + ([string]$tool.ToolNumber -replace '^(?i)T\s*','') }
        $referenceValue = if (-not [string]::IsNullOrWhiteSpace([string]$tool.ManufacturerPartNumber)) {
            [string]$tool.ManufacturerPartNumber
        } else { [string]$tool.PartNumber }
        $missingReference = [string]::IsNullOrWhiteSpace($referenceValue)
        if (-not $missingReference) { $toolsWithReferences++ }
        $manufacturerHtml = if ([string]::IsNullOrWhiteSpace([string]$tool.Manufacturer)) { '' } else {
            '<span class="brand">' + (& $escape $tool.Manufacturer) + '</span>'
        }
        $referenceHtml = if ($missingReference) { '' } else {
            $refKind = if ([string]::IsNullOrWhiteSpace([string]$tool.ManufacturerPartNumber)) { 'Réf. PDM' } else { 'Réf. fabricant' }
            '<div class="reference"><span>' + $refKind + '</span><strong>' + (& $escape $referenceValue) + '</strong></div>'
        }
        $specs = @(
            (Format-GammeToolSpec 'Ø' $tool.DiameterMm 'mm'),
            (Format-GammeToolSpec 'Lc' $tool.CutLengthMm 'mm'),
            (Format-GammeToolSpec 'Queue' $tool.ShankMm 'mm'),
            (Format-GammeToolSpec 'Montage' $tool.ToolingSystem)
        ) | Where-Object { $_ }
        $specHtml = if ($specs.Count -gt 0) { $specs -join '' } else { '<span class="spec-muted">Dimensions non publiées</span>' }
        $searchValue = @($t, $tool.PdmName, $tool.ToolType, $tool.Manufacturer, $tool.ManufacturerPartNumber, $tool.PartNumber, $tool.ToolingSystem, $tool.PdmId) -join ' '
        $searchHtml = & $escape $searchValue
        $missingFlag = if ($missingReference) { 'true' } else { 'false' }
        $details = @()
        if (-not [string]::IsNullOrWhiteSpace([string]$tool.Programs)) { $details += '<span><b>Programme</b> ' + (& $escape $tool.Programs) + '</span>' }
        if (-not [string]::IsNullOrWhiteSpace([string]$tool.PartNumber)) { $details += '<span><b>Référence PDM</b> ' + (& $escape $tool.PartNumber) + '</span>' }
        if (-not [string]::IsNullOrWhiteSpace([string]$tool.PdmId)) { $details += '<span><b>ID PDM</b> ' + (& $escape $tool.PdmId) + '</span>' }
        $detailsHtml = if ($details.Count -gt 0) { '<details class="tool-details"><summary>Informations PDM</summary><div>' + ($details -join '') + '</div></details>' } else { '' }
        $opsLabel = if ([string]::IsNullOrWhiteSpace([string]$tool.OperationCount)) { 'Nombre d''opérations inconnu' } else { ([string]$tool.OperationCount) + ' op.' }
        $firstCallText = if ($null -eq $entry.FirstOperation) { 'Appel non confirmé' } else { '1er appel n°' + $entry.FirstOperation }
        $card = '<article class="tool-card" data-tool-card data-tool-number="' + (& $escape $t) + '" data-search="' + $searchHtml + '" data-missing-ref="' + $missingFlag + '">' +
            '<div class="tool-hero"><div class="tool-image">' + $preview + '</div><div class="tool-info"><div class="tool-head"><span class="tool-t">' + (& $escape $t) + '</span>' + $manufacturerHtml + '</div>' +
            '<h3 title="' + (& $escape $tool.PdmName) + '">' + (& $escape $tool.PdmName) + '</h3><p class="tool-type">' + (& $escape $tool.ToolType) + '</p>' + $referenceHtml + '</div></div>' +
            '<div class="tool-specs">' + $specHtml + '</div><footer><span class="op-count">' + (& $escape $firstCallText) + ' · ' + (& $escape $opsLabel) + '</span>' + $detailsHtml + '</footer></article>'
        [void]$toolCards.AppendLine($card)
        $tableThumb = if ($hasPreview) { '<img class="tool-thumb" src="' + $thumbByIndex[$i] + '" alt="">' } else { '<span class="none">—</span>' }
        [void]$toolRows.AppendLine(('<tr data-tool-row data-tool-number="{3}" data-search="{0}" data-missing-ref="{1}"><td>{2}</td><td class="cell-t"><b>{3}</b></td><td><strong>{4}</strong></td><td>{5}</td><td class="num">{6}</td><td class="num">{7}</td><td>{8}</td><td>{9}</td><td>{10}</td><td class="num">{11}</td><td>{12}</td><td class="num">{13}</td></tr>' -f
            $searchHtml, $missingFlag, $tableThumb, (& $escape $t), (& $escape $tool.PdmName), (& $escape $tool.ToolType), (& $escape $tool.DiameterMm),
            (& $escape $tool.CutLengthMm), (& $escape $tool.ToolingSystem), (& $escape $tool.Manufacturer),
            (& $escape $tool.ManufacturerPartNumber), (& $escape $tool.OperationCount), (& $escape $tool.PartNumber), (& $escape $entry.FirstOperation)))
        [void]$csvTools.Add([pscustomobject]@{
            PremierAppel=$entry.FirstOperation; T=$tool.ToolNumber; Outil=$tool.PdmName; Type=$tool.ToolType; DiametreMm=$tool.DiameterMm;
            LongueurCoupeMm=$tool.CutLengthMm; QueueMm=$tool.ShankMm; Montage=$tool.ToolingSystem;
            Fabricant=$tool.Manufacturer; ReferenceFabricant=$tool.ManufacturerPartNumber;
            Operations=$tool.OperationCount; Programmes=$tool.Programs; Reference=$tool.PartNumber;
            Apercu=$(if($thumbByIndex.ContainsKey($i)){$thumbByIndex[$i]}else{''})
        })
    }

    $style = @'
<style>
:root{--ink:#1c2936;--muted:#667582;--line:#dce3e9;--wash:#f4f7f9;--blue:#1f557a;--alert:#a45b20}
*{box-sizing:border-box}body{font:13px/1.45 'Segoe UI',Arial,sans-serif;background:#f2f5f8;color:var(--ink);margin:0}
header{background:#172b3c;color:white;padding:22px clamp(16px,4vw,48px)}header h1{font-size:23px;margin:0 0 4px;letter-spacing:-.35px}header p{margin:3px 0;color:#c4d2dc}
nav{position:sticky;top:0;z-index:3;background:white;border-bottom:1px solid var(--line);padding:10px clamp(16px,4vw,48px);display:flex;gap:8px;flex-wrap:wrap}
nav a,nav button{padding:7px 12px;border:1px solid #ccd7df;border-radius:6px;background:#fff;color:#24465f;text-decoration:none;cursor:pointer;font:inherit}
nav a.current{color:white;background:#24547a;border-color:#24547a}nav button{margin-left:auto}
main{max-width:1540px;margin:0 auto;padding:22px clamp(14px,3vw,32px)}.notice{color:#6a571c;background:#fff9e7;border:1px solid #eee1b5;border-radius:6px;padding:10px 14px;margin:0 0 16px}
.overview{display:flex;gap:14px;flex-wrap:wrap;padding:0 0 17px}.stat{background:white;border:1px solid var(--line);border-radius:8px;padding:12px 18px;min-width:150px}.stat strong{display:block;font-size:22px}.stat span{font-size:11px;color:var(--muted)}
.phase,.sheet{background:white;border:1px solid var(--line);border-radius:9px;margin-bottom:17px;overflow:hidden}.phase-top{padding:18px 20px 12px;display:flex;align-items:center;justify-content:space-between;gap:18px;flex-wrap:wrap}
.eyebrow{display:block;font-size:10px;letter-spacing:1.3px;color:#7b8b99;font-weight:700}h2{font-size:22px;letter-spacing:-.4px;margin:3px 0}.phase-metrics{display:flex;flex-wrap:wrap;gap:8px}.phase-metrics span{padding:5px 10px;background:var(--wash);border-radius:5px;color:#657483;font-size:11px}.phase-metrics b{font-size:15px;color:var(--ink)}.phase-metrics .metric-check{color:#9d5c22}
.phase-context{font-size:11px;color:#5b6f7f;padding:0 20px 14px;overflow-wrap:anywhere}.phase-context b{color:#304657}.separator{padding:0 7px}
.wcs-band{display:flex;align-items:center;justify-content:space-between;gap:10px;background:#ecf3f7;border-top:1px solid var(--line);padding:7px 20px;color:#345870;font-size:12px}.wcs-band span{font-size:11px;color:#688092}
table{width:100%;border-collapse:collapse;font-size:11px}th{text-align:left;font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:.2px;color:#5b7080;background:#f7f9fb}th,td{padding:9px 10px;border-bottom:1px solid #e5eaf0;vertical-align:middle}tbody tr:last-child td{border-bottom:0}tbody tr:hover{background:#fafcfe}th.num,td.num{text-align:right;white-space:nowrap}.opname{width:30%;min-width:170px}.opname b{font-weight:600;font-size:12px}.tool-cell{display:flex;align-items:center;gap:7px;min-width:130px}.tool-cell small{display:block;color:var(--muted);font-size:10px}.thumb-sm{width:34px;height:40px;object-fit:contain}.status{font-size:10px;padding:3px 7px;border-radius:4px;white-space:nowrap;display:inline-block}.status.warn{color:#965015;background:#fff2e3}.status.neutral{color:#516a80;background:#edf2f6}
.op-details{margin:4px 0 0;font-size:10px;color:#526d82}.op-details summary{cursor:pointer;display:inline-block;border-bottom:1px dotted #9bb0be;user-select:none}.op-details>div{display:flex;flex-wrap:wrap;gap:4px 10px;margin-top:7px;padding:7px;background:#f7fafc;border-radius:4px}.op-details b{color:#405360}.detail-warn{color:#9a541b}
.sheet{padding:20px}.sheet h2{margin:0 0 5px}.sheet-lead{margin:0;color:var(--muted)}
.tool-summary{display:flex;flex-wrap:wrap;gap:7px;margin-top:10px}.tool-summary span{font-size:11px;border:1px solid #dce6ec;color:#506879;background:#f8fafb;border-radius:15px;padding:4px 10px}
.tools-bar{display:flex;gap:12px;align-items:center;justify-content:space-between;flex-wrap:wrap;padding:16px 0 14px;margin-top:10px;border-top:1px solid var(--line)}
.tools-search{font:inherit;border:1px solid #cbd6e0;border-radius:7px;background:white;padding:9px 12px;min-width:240px;max-width:100%;flex:1}.tools-search:focus{outline:2px solid #aac7db;outline-offset:1px}
.tools-actions{display:flex;gap:8px;align-items:center;flex-wrap:wrap}.view-switch{display:flex;border:1px solid #cbd6e0;border-radius:7px;padding:3px;background:#f5f8fa;gap:2px}
.view-switch button{font:inherit;border:0;border-radius:5px;color:#526777;background:transparent;padding:7px 13px;cursor:pointer}.view-switch button[aria-pressed="true"]{background:#fff;color:#194c6d;box-shadow:0 1px 4px #c7d4dd;font-weight:650}
.filter-toggle{font:inherit;background:#fff;color:#526777;border:1px solid #cbd6e0;border-radius:7px;padding:9px 12px;cursor:pointer}.filter-toggle[aria-pressed="true"]{background:#e9f3f8;border-color:#93bdd4;color:#205f80}
.result-count{font-size:11px;color:#668096;margin-bottom:12px}.is-hidden{display:none!important}.tool-empty{padding:38px;text-align:center;border:1px dashed #cad9e3;border-radius:8px;color:#63798b}
.tool-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(270px,1fr));gap:12px}.tool-card{border:1px solid #dbe4ec;border-radius:9px;background:#fff;overflow:hidden;box-shadow:0 2px 7px rgba(32,52,70,.035);transition:border-color .15s,box-shadow .15s}
.tool-card:hover{border-color:#b7cbd9;box-shadow:0 4px 12px rgba(26,62,90,.09)}.tool-hero{padding:13px;display:flex;gap:12px;min-height:116px}
.tool-image{width:88px;min-width:88px;min-height:96px;display:grid;place-items:center;background:#f3f6f8;border-radius:6px}.tool-thumb{width:80px;height:92px;object-fit:contain}.none{font-size:10px;color:#8c9aa5;text-align:center;line-height:1.3;padding:8px}
.tool-info{min-width:0;flex:1}.tool-head{display:flex;flex-wrap:wrap;justify-content:space-between;gap:4px;align-items:center}.tool-t{font-size:12px;font-weight:750;color:#1e6188}.brand{font-weight:700;font-size:10px;color:#5c7483}
.tool-info h3{font-size:13px;line-height:1.3;margin:6px 0 5px;overflow-wrap:anywhere}.tool-type{font-size:11px;color:var(--muted);margin:0 0 8px}.reference{font-size:10px;color:#718391;overflow-wrap:anywhere}.reference strong{display:block;color:#304e64;font-weight:600;font-size:11px}
.tool-specs{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:9px 10px;padding:10px 14px;background:#f7f9fb;border-top:1px solid #edf1f4;border-bottom:1px solid #edf1f4}.tool-spec small{font-size:10px;display:block;color:#718495}.tool-spec strong{font-size:12px;color:#263f51}.spec-muted{color:#8394a1;font-size:11px}
.tool-card footer{padding:9px 14px;color:#667b8b;font-size:11px;display:flex;justify-content:space-between;align-items:center;gap:9px;flex-wrap:wrap}.op-count{font-weight:650;color:#496576}
.tool-details{font-size:10px}.tool-details summary{cursor:pointer;color:#2d6382}.tool-details>div{display:flex;gap:5px;flex-direction:column;max-width:100%;padding:7px 0;overflow-wrap:anywhere}.tool-details b{color:#3c5364}
.tool-table-block{overflow-x:auto;border:1px solid #dbe4ec;border-radius:8px}.tool-table-block table{min-width:910px;font-size:11px}.tool-table-block th,.tool-table-block td{padding:10px 9px}.tool-table-block tbody tr:nth-child(even){background:#fafbfc}.tool-table-block tbody tr:hover{background:#eff6fa}.tool-table-block .tool-thumb{width:36px;height:40px}.tool-table-block .cell-t{color:#286286}
@media (max-width:1000px){.op-table{display:block;overflow-x:auto;white-space:nowrap}.opname{white-space:normal;min-width:200px}}
@page{size:A4 landscape;margin:10mm}
@media print{body{background:white;font-size:10px}header{background:white;color:#1b2b36;padding:0 0 10px;border-bottom:2px solid #41596a}header h1{font-size:17px}header p{color:#485c6c}nav,.notice,.overview,.op-details,.tool-grid,.tools-bar,.tool-summary,.result-count,.tool-empty{display:none!important}main{max-width:none;padding:8px 0}.phase,.sheet{border:0;border-radius:0;overflow:visible;margin:0 0 12px}.phase-top{padding:8px 0 6px}.phase h2{font-size:17px}.phase-metrics span{padding:3px 6px}.phase-context{padding:0 0 7px}.wcs-band{padding:5px 7px;break-after:avoid;-webkit-print-color-adjust:exact;print-color-adjust:exact}table{font-size:9px}th,td{padding:5px;border-bottom:1px solid #cfd7de}th{background:#eef2f5!important;-webkit-print-color-adjust:exact;print-color-adjust:exact}thead{display:table-header-group}tr{break-inside:avoid}.tool-table-block,.tool-table-block.is-hidden{display:block!important;overflow:visible;border:0}.tool-table-block>table{display:table!important;min-width:0}.tool-table-block tr.is-hidden{display:table-row!important}.sheet{padding:0}.status{background:none!important;padding:0}.tool-cell small{font-size:8px}.thumb-sm{width:25px;height:29px}}
</style>
'@
    $nav = '<nav><a class="__GAMME__" href="Gamme-Usinage.html">Gamme</a><a class="__TOOLS__" href="Liste-Outils.html">Outils</a><a href="CAM-Setup.html">Dossier CAM</a><a href="TopSolid-CAM-Donnees.xlsx">Excel</a><button onclick="window.print()">Imprimer / PDF</button></nav>'
    $headerPrefix = '<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' + $style + '</head><body><header><h1>__TITLE__</h1><p>' + (& $escape $rootName) + ' · ' + (& $escape $machines) + ' · ' + (& $escape $parts) + '</p><p>Édité le ' + (& $escape $generated) + ' · Données issues de TopSolid / aperçus PDM</p></header>'
    $headerGamme = $headerPrefix.Replace('__TITLE__','Gamme d''usinage').Replace('__GAMME__','current').Replace('__TOOLS__','')
    $headerTools = $headerPrefix.Replace('__TITLE__','Liste des outils').Replace('__GAMME__','').Replace('__TOOLS__','current')
    $notice = '<p class="notice">Ordre des opérations tel que retourné par TopSolid CAM ; ordre du programme CN non vérifié. Avant fabrication, contrôler origines, conditions de coupe, montage, collisions et simulation CN.</p>'
    $overview = '<div class="overview"><div class="stat"><strong>' + $phases.Count + '</strong><span>Phases</span></div><div class="stat"><strong>' + $operations.Count + '</strong><span>Opérations</span></div><div class="stat"><strong>' + $tools.Count + '</strong><span>Outils</span></div><div class="stat"><strong>' + $warningCount + '</strong><span>Opérations à vérifier</span></div></div>'
    $gammeHtml = $headerGamme + $nav.Replace('__GAMME__','current').Replace('__TOOLS__','') + '<main>' + $notice + $overview + $reportRows.ToString() + '</main></body></html>'
    $toolTable = '<div id="tools-table" class="tool-table-block is-hidden"><table><thead><tr><th>Aperçu</th><th>T</th><th>Outil</th><th>Type</th><th class="num">Ø</th><th class="num">Lc</th><th>Montage</th><th>Fabricant</th><th>Réf. fabricant</th><th class="num">Ops</th><th>Référence PDM</th><th class="num">1er appel</th></tr></thead><tbody>' + $toolRows.ToString() + '</tbody></table></div>'
    $toolToolbar = '<div class="tools-bar"><input id="tools-search" class="tools-search" type="search" placeholder="Rechercher T, nom, fabricant, référence…" aria-label="Rechercher les outils">' +
        '<div class="tools-actions"><button id="tools-no-ref" type="button" class="filter-toggle" aria-pressed="false">Sans référence</button>' +
        '<div class="view-switch" role="group" aria-label="Mode d''affichage"><button id="show-cards" type="button" aria-pressed="true">Cartes</button><button id="show-table" type="button" aria-pressed="false">Tableau</button></div></div></div>'
    $toolScript = @'
<script>
(function () {
  'use strict';
  var search = document.getElementById('tools-search');
  var cardsBtn = document.getElementById('show-cards');
  var tableBtn = document.getElementById('show-table');
  var missingBtn = document.getElementById('tools-no-ref');
  var cards = document.getElementById('tools-cards');
  var table = document.getElementById('tools-table');
  var items = Array.prototype.slice.call(document.querySelectorAll('[data-tool-card]'));
  var rows = Array.prototype.slice.call(document.querySelectorAll('[data-tool-row]'));
  var result = document.getElementById('tools-result');
  var empty = document.getElementById('tools-empty');
  var view = 'cards';
  function normalized(s) { return String(s || '').toLocaleLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, ''); }
  function apply() {
    var needle = normalized(search.value.trim());
    var missing = missingBtn.getAttribute('aria-pressed') === 'true';
    var toolNumberQuery = /^t[0-9]+[a-z]?$/.test(needle);
    var shown = 0;
    items.forEach(function(item, idx) {
      var textMatch = toolNumberQuery ? normalized(item.getAttribute('data-tool-number')) === needle : normalized(item.getAttribute('data-search')).indexOf(needle) !== -1;
      var ok = (!missing || item.getAttribute('data-missing-ref') === 'true') && textMatch;
      item.classList.toggle('is-hidden', !ok);
      if (rows[idx]) rows[idx].classList.toggle('is-hidden', !ok);
      if (ok) shown++;
    });
    result.textContent = shown + ' / ' + items.length + ' outils';
    empty.classList.toggle('is-hidden', shown !== 0);
  }
  function setView(next) {
    view = next;
    cards.classList.toggle('is-hidden', view !== 'cards');
    table.classList.toggle('is-hidden', view !== 'table');
    cardsBtn.setAttribute('aria-pressed', view === 'cards' ? 'true' : 'false');
    tableBtn.setAttribute('aria-pressed', view === 'table' ? 'true' : 'false');
  }
  cardsBtn.addEventListener('click', function(){ setView('cards'); });
  tableBtn.addEventListener('click', function(){ setView('table'); });
  missingBtn.addEventListener('click', function(){ missingBtn.setAttribute('aria-pressed', missingBtn.getAttribute('aria-pressed') === 'true' ? 'false' : 'true'); apply(); });
  search.addEventListener('input', apply);
  apply();
}());
</script>
'@
    $toolSummary = '<div class="tool-summary"><span>' + $toolsWithPreview + ' aperçus PDM</span><span>' + $toolsWithReferences + ' références</span><span>' + ($tools.Count - $toolsWithReferences) + ' sans référence</span></div>'
    $toolsHtml = $headerTools + $nav.Replace('__TOOLS__','current').Replace('__GAMME__','') + '<main><section class="sheet"><h2>Outils du projet (' + $tools.Count + ')</h2>' +
        '<p class="sheet-lead">Outils classés par premier appel dans la séquence CAM TopSolid · Aperçus issus du PDM · Outils non associés en fin de liste</p>' + $toolSummary + $toolToolbar +
        '<div id="tools-result" class="result-count" aria-live="polite"></div><div id="tools-empty" class="tool-empty is-hidden">Aucun outil pour ce filtre.</div>' +
        '<div class="tool-grid" id="tools-cards">' + $toolCards.ToString() + '</div>' + $toolTable + '</section></main>' + $toolScript + '</body></html>'
    $enc = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText((Join-Path $OutputRoot 'Gamme-Usinage.html'), $gammeHtml, $enc)
    [IO.File]::WriteAllText((Join-Path $OutputRoot 'Liste-Outils.html'), $toolsHtml, $enc)
    @($csvOps) | Export-Csv -LiteralPath (Join-Path $OutputRoot 'gamme-operations.csv') -NoTypeInformation -Encoding UTF8
    @($csvTools) | Export-Csv -LiteralPath (Join-Path $OutputRoot 'gamme-tools.csv') -NoTypeInformation -Encoding UTF8
    return [pscustomobject]@{ Phases=$phases.Count; Operations=$operations.Count; Tools=$tools.Count; Files=@('Gamme-Usinage.html','Liste-Outils.html','gamme-operations.csv','gamme-tools.csv') }
}
