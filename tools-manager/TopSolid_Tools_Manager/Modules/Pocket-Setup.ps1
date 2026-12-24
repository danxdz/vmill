# Tool/pocket setup workflow: read-only enumeration, portable snapshots, safe comparison.
# Read-only comparison and explicit, guarded single-tool Add (TEST).
# Native ownership and the existing unresolved-inventory gate remain mandatory.
$script:TsmPocketSetupFolder = Join-Path (Split-Path -Parent $PSScriptRoot) 'ToolSetups'

# Native CAM occurrence Pot is a logical T/P position, not a physical
# pocket ID or a Siemens D correction number. Do not infer either from it.
function Get-TsmPocketNativePosition {
    param([string]$CamParameterText)
    $pots=@([regex]::Matches($CamParameterText,'(?im)^[ \t]*(?:Pot|Pocket)[ \t]*=[ \t]*([^\r\n]*)') | ForEach-Object { $_.Groups[1].Value.Trim() } | Select-Object -Unique)
    $carriers=@([regex]::Matches($CamParameterText,'(?im)^[ \t]*ElementMontageOutil[ \t]*=[ \t]*([^\r\n]+)') | ForEach-Object { $_.Groups[1].Value.Trim().ToUpperInvariant() } | Select-Object -Unique)
    if($pots.Count -ne 1 -or $carriers.Count -ne 1 -or $carriers[0] -notmatch '^(TOURELLE|TURRET)(?:[ \t]+[0-9]+)?$' -or $pots[0] -notmatch '^T[ \t]*[1-9]\d*(?:[ \t]*-[ \t]*P[ \t]*[1-9]\d*)?$'){return $null}
    return [pscustomobject]@{Position=($pots[0] -replace '\s','').ToUpperInvariant();Carrier=$carriers[0]}
}

# Read the same occurrence fields used by CAM Inspector, without expensive
# catalogue metadata or cross-document tool caches.
# Read occurrence identity independently of the typed PDM object. The native
# all-versions parameter is a comparison key, NOT a writable PdmObjectId.
# Explicit degree values only; absent/ambiguous values are not zero.
function Get-TsmPocketAngleDegrees {
    param($Values)
    $v=@($Values|Where-Object {$_}|Select-Object -Unique)
    if($v.Count -ne 1 -or $v[0] -notmatch '^([+-]?(?:\d+(?:[,.]\d+)?|[,.]\d+))\s*°$'){return $null}
    $number=0.0
    if([double]::TryParse(($matches[1] -replace ',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number) -and -not [double]::IsInfinity($number) -and -not [double]::IsNaN($number)){return $number}
    return $null
}
function Test-TsmMountAngleMatches {
    param($Actual,$Expected)
    if($null -eq $Actual -or $null -eq $Expected){return $false}
    $a=[double]$Actual;$b=[double]$Expected
    if([double]::IsNaN($a) -or [double]::IsInfinity($a) -or [double]::IsNaN($b) -or [double]::IsInfinity($b)){return $false}
    # Compare modulo one revolution; 180 and -180 are equivalent.
    $delta=(($a-$b)%360.0+360.0)%360.0
    return ([Math]::Min($delta,360.0-$delta) -le 0.01)
}
function Get-TsmPocketOccurrenceEvidence {
    param([string]$CamParameterText,[string]$TypedPdmId='')
    $values=@{}
    foreach($line in ($CamParameterText -split '\r?\n')) {
        if($line -match '^\s*([^=]+?)\s*=\s*(.*?)\s*$') {
            $n=$matches[1].Trim();$v=$matches[2].Trim()
            if(-not $values.ContainsKey($n)){$values[$n]=@()}
            $values[$n]=@($values[$n])+@($v)
        }
    }
    $ids=@($values['IdentifiantPdmToutesVersions']|Where-Object {$_}|Select-Object -Unique)
    $nativeId=if($ids.Count -eq 1 -and $ids[0] -match '^[0-9]+_[A-Za-z0-9_-]+&[A-Za-z0-9_]+$'){[string]$ids[0]}else{''}
    $id=$TypedPdmId;$origin=if($id){'Typed PDM'}else{''}
    if($ids.Count -gt 1 -or ($id -and $nativeId -and $id -ne $nativeId)){$id='';$origin='Conflicting native identity'}
    elseif(-not $id -and $nativeId){$id=$nativeId;$origin='Native all-versions PDM'}
    $precise=@($values['IdentifiantPdmVersionPrécise']|Where-Object {$_}|Select-Object -Unique)
    $lengths=@($values['SortieQueueOutil']|Where-Object {$_}|Select-Object -Unique)
    $mm=$null
    if($lengths.Count -eq 1 -and $lengths[0] -match '^([+-]?\d+(?:[,.]\d+)?)\s*mm$'){
        $n=0.0
        if([double]::TryParse(($matches[1] -replace ',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n)){$mm=$n}
    }
    $pos=Get-TsmPocketNativePosition $CamParameterText
    return [pscustomobject]@{toolPdmId=$id;identityOrigin=$origin;precisePdmId=if($precise.Count -eq 1){[string]$precise[0]}else{''};stickoutMm=$mm;indexationDeg=(Get-TsmPocketAngleDegrees $values['AngleIndexationOutil']);orientationDeg=(Get-TsmPocketAngleDegrees $values['AngleOrientationOutil']);inclinationDeg=(Get-TsmPocketAngleDegrees $values['AngleInclinaisonOutil']);logicalPosition=[string]$pos.Position;logicalCarrier=[string]$pos.Carrier}
}
function Get-TsmPocketLiveEvidence {
    param($Tool,[string]$TypedPdmId='')
    $lines=New-Object System.Collections.Generic.List[string]
    foreach($p in @($script:CamTools.GetParameters($Tool))) {
        try{$n=[string]$script:CamParameters.GetLocalizedName($p)}catch{continue}
        if($n -notin @('Pot','Pocket','ElementMontageOutil','IdentifiantPdmToutesVersions','IdentifiantPdmVersionPrécise','SortieQueueOutil','AngleIndexationOutil','AngleOrientationOutil','AngleInclinaisonOutil')){continue}
        try{$v=[string]$script:CamParameters.ToStringValue($p)}catch{continue}
        [void]$lines.Add(($n+' = '+$v))
    }
    return (Get-TsmPocketOccurrenceEvidence ($lines -join "`n") $TypedPdmId)
}
function Get-TsmPocketLivePosition {
    param($Tool)
    $e=Get-TsmPocketLiveEvidence $Tool
    if($e.logicalPosition){return [pscustomobject]@{Position=$e.logicalPosition;Carrier=$e.logicalCarrier}}
}
function Get-TsmPocketIdentityComparison {
    param($SourceTool,$TargetTool)
    $a=[string]$SourceTool.toolPdmId;$b=[string]$TargetTool.toolPdmId
    if(-not $a -or -not $b){return [pscustomobject]@{Action='Review';Reason='Native PDM identity missing; names alone are not proof.'}}
    if($a -ne $b){return [pscustomobject]@{Action='Conflict';Reason='Different native PDM tools; replacement needs review.'}}
    $av=[string]$SourceTool.precisePdmId;$bv=[string]$TargetTool.precisePdmId
    if($av -and $bv -and $av -ne $bv){return [pscustomobject]@{Action='Adjust';Reason='Same tool family; precise PDM revisions differ.'}}
    if($null -ne $SourceTool.stickoutMm -and $null -ne $TargetTool.stickoutMm -and [Math]::Abs([double]$SourceTool.stickoutMm-[double]$TargetTool.stickoutMm) -gt 0.01){
        return [pscustomobject]@{Action='Adjust';Reason=('Same PDM tool; stick-out master {0:0.###} / target {1:0.###} mm.' -f $SourceTool.stickoutMm,$TargetTool.stickoutMm)}
    }
    foreach($field in @('indexationDeg','orientationDeg','inclinationDeg')){
        if($null -ne $SourceTool.$field -and $null -ne $TargetTool.$field -and -not (Test-TsmMountAngleMatches $TargetTool.$field $SourceTool.$field)){
            return [pscustomobject]@{Action='Adjust';Reason=('Same PDM tool; '+$field+' master '+$SourceTool.$field+'° / target '+$TargetTool.$field+'°.')}
        }
    }
    $reason=if($null -eq $SourceTool.stickoutMm -or $null -eq $TargetTool.stickoutMm){'Same native PDM tool; calculated length unavailable.'}else{'Same native PDM tool; reported ShankDistance agrees (not articulation displacement).'}
    $complete=$true;foreach($field in @('indexationDeg','orientationDeg','inclinationDeg')){if(-not (Test-TsmMountAngleMatches $TargetTool.$field $SourceTool.$field)){$complete=$false}}
    if($complete){$reason+=' Reported angles agree.'}else{$reason+=' Reported angles not fully available.'}
    return [pscustomobject]@{Action='Match';Reason=($reason+' Actual joint distances and offsets NOT verified.')}
}

function Get-TsmPocketSlotKey {
    param($Slot)
    if ($null -eq $Slot) { return '' }
    $carrier=([string]$Slot.carrier).Trim()
    $pocket=([string]$Slot.pocket).Trim()
    if (-not $carrier -or -not $pocket) { return '' }
    return ($carrier.ToUpperInvariant()+' / '+$pocket.ToUpperInvariant())
}

# Keep all native tools belonging to a physical station. GetTool returns a
# List<ElementId>; multi-tool turret carriers are not single-tool pockets.
# Old v1 setup snapshots carry only the legacy single-tool fields.
function Get-TsmPocketToolEntries {
    param($Slot)
    $items=New-Object System.Collections.ArrayList
    if ($null -eq $Slot) { return @() }
    if ($null -ne $Slot.PSObject.Properties['tools'] -and $null -ne $Slot.tools) {
        foreach ($tool in @($Slot.tools)) {
            if ($null -eq $tool) { continue }
            [void]$items.Add([pscustomobject]@{
                toolPdmId=[string]$tool.toolPdmId
                toolName=[string]$tool.toolName
                nativeToolKey=[string]$tool.nativeToolKey
                logicalPosition=[string]$tool.logicalPosition
                logicalCarrier=[string]$tool.logicalCarrier
                precisePdmId=[string]$tool.precisePdmId;stickoutMm=$tool.stickoutMm;indexationDeg=$tool.indexationDeg;orientationDeg=$tool.orientationDeg;inclinationDeg=$tool.inclinationDeg;identityOrigin=[string]$tool.identityOrigin
            })
        }
    }
    if ($items.Count -eq 0 -and [int]$Slot.toolCount -eq 1) {
        [void]$items.Add([pscustomobject]@{
            toolPdmId=[string]$Slot.toolPdmId
            toolName=[string]$Slot.toolName
            nativeToolKey=''
        })
    }
    return @($items.ToArray())
}

# GetTools(doc,$false) and GetTools(doc,$true) can expose distinct native
# instances of the SAME PDM assembly (e.g. T1-P1 and T1-P2). Reconcile by
# native tool element key, never by T number or by PDM identity alone.
# Unlocated instances are displayed for review, not assigned to guessed pockets.
function Get-TsmPocketUnlocatedTools {
    param($Setup,[object[]]$CamTools)
    $located=@{}
    foreach ($slot in @($Setup.pockets)) {
        if(Test-TsmPocketVirtual $slot){continue}
        foreach ($item in @(Get-TsmPocketToolEntries $slot)) {
            $key=([string]$item.nativeToolKey).Trim()
            if($key){$located[$key.ToUpperInvariant()]=$true}
        }
    }
    $missing=New-Object System.Collections.ArrayList
    $seen=@{}
    foreach ($tool in @($CamTools)) {
        if($null -eq $tool){continue}
        $key=([string]$tool.nativeToolKey).Trim()
        # A missing native key cannot be resolved to a physical pocket safely.
        $identity=if($key){'NATIVE:'+ $key.ToUpperInvariant()}else{'UNKNOWN:'+ [string]$missing.Count}
        if($key -and $seen.ContainsKey($identity)){continue}
        $seen[$identity]=$true
        if($key -and $located.ContainsKey($key.ToUpperInvariant())){continue}
        [void]$missing.Add([pscustomobject]@{
            nativeToolKey=[string]$key;toolPdmId=[string]$tool.toolPdmId
            toolName=[string]$tool.toolName;toolNumber=[string]$tool.toolNumber
            logicalPosition=[string]$tool.logicalPosition;logicalCarrier=[string]$tool.logicalCarrier
            precisePdmId=[string]$tool.precisePdmId;stickoutMm=$tool.stickoutMm;indexationDeg=$tool.indexationDeg;orientationDeg=$tool.orientationDeg;inclinationDeg=$tool.inclinationDeg;identityOrigin=[string]$tool.identityOrigin
        })
    }
    return @($missing.ToArray())
}

# These rows stay visible with Turret only enabled because they are explicitly
# NOT yet mapped to a physical pocket. A real T1-P2 must never vanish merely
# because only T1-P1 was returned by the pocket enumeration.
function Get-TsmPocketUnlocatedReviewRows {
    param($Source,$Target)
    $rows=New-Object System.Collections.ArrayList
    $groups=@{};$paired=@{Source=@{};Target=@{}}
    foreach($side in @('Source','Target')) {
        $setup=if($side -eq 'Source'){$Source}else{$Target}
        foreach($slot in @($setup.pockets)) {
            if(-not (Test-TsmPocketVirtual $slot)){continue}
            foreach($item in @(Get-TsmPocketToolEntries $slot)) {
                if([string]$item.nativeToolKey){$paired[$side][[string]$item.nativeToolKey]=$true}
            }
        }
    }
    foreach($side in @('Source','Target')) {
        $setup=if($side -eq 'Source'){$Source}else{$Target}
        foreach($tool in @($setup.unlocatedTools)) {
            if($null -eq $tool -or $paired[$side].ContainsKey([string]$tool.nativeToolKey)){continue}
            $position=[string]$tool.logicalPosition;$carrier=[string]$tool.logicalCarrier
            $native=[string]$tool.nativeToolKey
            if(-not $native -or $position -notmatch '^T[1-9]\d*(?:-P[1-9]\d*)?$' -or $carrier -notmatch '^(TOURELLE|TURRET)(?:[ \t]+[0-9]+)?$'){continue}
            $key=($carrier+' / '+$position).ToUpperInvariant()
            if(-not $groups.ContainsKey($key)){$groups[$key]=@{Source=@();Target=@()}}
            $groups[$key][$side]=@($groups[$key][$side])+@($tool)
        }
    }
    foreach($key in @($groups.Keys | Sort-Object)) {
        $g=$groups[$key];$a=@($g.Source);$b=@($g.Target)
        # Do not silently collapse duplicate native positions or match an
        # unlocated tool to a different tool already found in a native pocket.
        if($a.Count -gt 1 -or $b.Count -gt 1){continue}
        $occupied=$false
        foreach($setup in @($Source,$Target)) {
            foreach($slot in @($setup.pockets)) {
                foreach($item in @(Get-TsmPocketToolEntries $slot)) {
                    if((([string]$item.logicalCarrier+' / '+[string]$item.logicalPosition).ToUpperInvariant()) -eq $key){$occupied=$true}
                }
            }
        }
        if($occupied){continue}
        $src=if($a.Count){$a[0]}else{$null};$dst=if($b.Count){$b[0]}else{$null}
        $action='Review';$reason='Native CAM position known; physical pocket ownership not verified.'
        if($src -and $dst -and [string]$src.toolPdmId -and [string]$dst.toolPdmId){
            if([string]$src.toolPdmId -eq [string]$dst.toolPdmId){$comparison=Get-TsmPocketIdentityComparison $src $dst;$reason=$comparison.Reason+' Physical pocket ownership not verified.';$action=$comparison.Action}
            else{$action='Conflict';$reason='Different PDM at native CAM position; physical pocket ownership not verified.'}
        }
        if($src){$paired['Source'][[string]$src.nativeToolKey]=$true}
        if($dst){$paired['Target'][[string]$dst.nativeToolKey]=$true}
        [void]$rows.Add([pscustomobject]@{
            Slot=('CAM LOGICAL / '+$key);DisplaySlot=($key -replace '^.* / ','');SourceTool=[string]$src.toolName;TargetTool=[string]$dst.toolName
            SourcePdmId=[string]$src.toolPdmId;TargetPdmId=[string]$dst.toolPdmId;SourceCount=$a.Count;TargetCount=$b.Count
            SourceNativeToolKey=[string]$src.nativeToolKey;TargetNativeToolKey=[string]$dst.nativeToolKey;SourceStickoutMm=$src.stickoutMm;TargetStickoutMm=$dst.stickoutMm;SourceIndexationDeg=$src.indexationDeg;TargetIndexationDeg=$dst.indexationDeg;SourceOrientationDeg=$src.orientationDeg;TargetOrientationDeg=$dst.orientationDeg;SourceInclinationDeg=$src.inclinationDeg;TargetInclinationDeg=$dst.inclinationDeg;SourcePrecisePdmId=[string]$src.precisePdmId;PhysicalPocketVerified=$false
            IsVirtual=$false;IsTurret=$true;Category='Turret';Action=$action;Reason=$reason
        })
    }
    foreach($side in @('Source','Target')) {
        $setup=if($side -eq 'Source'){$Source}else{$Target}
        $i=0
        foreach($tool in @($setup.unlocatedTools)) {
            if($null -eq $tool){continue}
            if($paired[$side].ContainsKey([string]$tool.nativeToolKey)){continue}
            $i++
            $name=([string]$tool.toolName).Trim()
            if(-not $name){$name='Unnamed CAM tool'}
            $number=([string]$tool.toolNumber).Trim()
            $hint=[string]$tool.logicalPosition
            if(-not $hint -and $number -match '^(?i)T?[1-9][0-9]*$'){$hint=('T'+($number -replace '^(?i)T',''))}
            $id=([string]$tool.nativeToolKey).Trim()
            $slot=('UNLOCATED / '+$side.ToUpperInvariant()+' #'+$i)
            $detail='CAM tool is not linked to a verified physical pocket. Possible second tool in a multi-position holder; check TopSolid T/P location.'
            [void]$rows.Add([pscustomobject]@{
                Slot=$slot;DisplaySlot=if($hint){$hint+' ?'}else{'Unknown #'+$i};SourceTool=if($side -eq 'Source'){$name}else{''};SourcePdmId=''
                TargetTool=if($side -eq 'Target'){$name}else{''};TargetPdmId=''
                SourceCount=if($side -eq 'Source'){1}else{0};TargetCount=if($side -eq 'Target'){1}else{0}
                IsVirtual=$false;IsTurret=([string]$tool.logicalCarrier -match '^(?i:TOURELLE|TURRET)(?:[ \t]+[0-9]+)?$');Action='Review';Reason=($detail+' Native key: '+$id)
            })
        }
    }
    return @($rows.ToArray())
}

function Format-TsmPocketToolSummary {
    param([object[]]$Tools,[int]$ReportedCount)
    if ($ReportedCount -le 0) { return '' }
    if (@($Tools).Count -eq 0) { return ('{0} tool(s) - identities unavailable' -f $ReportedCount) }
    $labels=New-Object System.Collections.ArrayList
    $n=0
    foreach ($item in @($Tools)) {
        $n++
        $name=[string]$item.toolName
        if (-not $name) { $name='Tool identity unavailable' }
        if ($ReportedCount -gt 1 -and [string]$item.logicalPosition) { $name=([string]$item.logicalPosition+' - '+$name) }
        elseif ($ReportedCount -gt 1) { $name=('{0}) {1}' -f $n,$name) }
        [void]$labels.Add($name)
    }
    return ($labels.ToArray() -join [Environment]::NewLine)
}

# Classification is independent of physical identity and display labels.
function Test-TsmPocketVirtual {
    param($Slot)
    if ($null -eq $Slot) { return $false }
    return ([string]$Slot.carrierKind -eq 'virtual' -or
            [string]$Slot.carrier -match '(?i)virtual|virtuell?e?' -or
            [string]$Slot.pocket -match '(?i)virtual|virtuell?e?')
}

# Read-only inventory capacity is not proof of completeness. Preserve the
# previous size envelope for experimental automatic Add, independently.
function Get-TsmPocketInventorySize {
    param([object[]]$Pockets)
    $physical=0;$virtual=0
    foreach($slot in @($Pockets)) {
        if($null -eq $slot){throw 'Pocket inventory contains an empty record.'}
        if(Test-TsmPocketVirtual $slot){$virtual++}else{$physical++}
    }
    return [pscustomobject]@{Physical=$physical;Virtual=$virtual;Total=($physical+$virtual)}
}
function Test-TsmPocketInventoryCapacity {
    param($Size,[bool]$ForAutomaticAdd=$false)
    $physicalLimit=4096;$totalLimit=16384
    if($ForAutomaticAdd){$physicalLimit=256;$totalLimit=1024}
    return ($null -ne $Size -and $Size.Total -gt 0 -and $Size.Physical -le $physicalLimit -and $Size.Total -le $totalLimit)
}
function Assert-TsmPocketReadCapacity {
    param([object[]]$Pockets,[string]$Context)
    $size=Get-TsmPocketInventorySize $Pockets
    if(-not (Test-TsmPocketInventoryCapacity $size)){
        throw ('{0}: pocket inventory outside read-only capacity: {1} physical, {2} virtual, {3} total (limits: 4096 physical / 16384 total). No partial snapshot.' -f $Context,$size.Physical,$size.Virtual,$size.Total)
    }
}
function Test-TsmPocketAutomaticAddCapacity {
    param($Source,$Target)
    return ((Test-TsmPocketInventoryCapacity (Get-TsmPocketInventorySize @($Source.pockets)) $true) -and
            (Test-TsmPocketInventoryCapacity (Get-TsmPocketInventorySize @($Target.pockets)) $true))
}

function Get-TsmPocketCategory {
    param($Slot,[object[]]$Tools=@())
    if($null -eq $Slot){return 'Unknown'}
    if(Test-TsmPocketVirtual $Slot){return 'Virtual'}
    if([string]$Slot.carrier -match '(?i)turret|tourelle' -or
        @($Tools | Where-Object { [string]$_.logicalCarrier -match '^(?i:TOURELLE|TURRET)(?:[ \t]+[0-9]+)?$' }).Count -gt 0){return 'Turret'}
    if([string]$Slot.carrierKind -eq 'magazine' -or [string]$Slot.carrier -match '(?i)magasin|magazine'){return 'Magazine'}
    if([string]$Slot.carrierKind -eq 'toolholder'){return 'Turret'}
    return 'Unknown'
}

function Get-TsmPocketCompactLabel {
    param($Slot,[string[]]$Logical=@(),[string]$Category='Unknown')
    $name=([string]$Slot.pocket).Trim()
    if($Category -eq 'Virtual'){return ('V / '+$name)}
    if($Category -eq 'Magazine'){return ('M / '+$name)}
    if($Logical.Count -eq 1){return [string]$Logical[0]}
    if($Logical.Count -gt 1){return ($Logical -join ' / ')}
    return $name
}

function Test-TsmPocketComparisonVisible {
    param($Row,[string]$Search='', [bool]$HideEmpty=$true, [bool]$HideVirtual=$true, [bool]$TurretOnly=$false,
          [bool]$HideMagazine=$false,[bool]$HideTurret=$false)
    if ($null -eq $Row) { return $false }
    if ($HideEmpty -and [int]$Row.SourceCount -eq 0 -and [int]$Row.TargetCount -eq 0) { return $false }
    $category=[string]$Row.Category
    if([bool]$Row.IsVirtual){$category='Virtual'}
    elseif([bool]$Row.IsTurret){$category='Turret'}
    elseif(-not $category){$category='Unknown'}
    if ($HideVirtual -and $category -eq 'Virtual') { return $false }
    if ($HideMagazine -and $category -eq 'Magazine') { return $false }
    if ($HideTurret -and $category -eq 'Turret') { return $false }
    if ($TurretOnly -and $category -ne 'Turret' -and [string]$Row.Slot -notlike 'UNLOCATED*') { return $false }
    if ($Search.Trim()) {
        $text=(@([string]$Row.Slot,[string]$Row.DisplaySlot,[string]$Row.SourceTool,[string]$Row.TargetTool,
                [string]$Row.Action,[string]$Row.Proposal,[string]$Row.Reason,$category) -join ' ')
        if ($text.IndexOf($Search.Trim(),[StringComparison]::OrdinalIgnoreCase) -lt 0) { return $false }
    }
    return $true
}

function Compare-TsmPocketSetups {
    param($Source,$Target)
    if ($null -eq $Source -or $null -eq $Target) { throw 'Both source and destination are required.' }
    if (-not $Source.machine -or -not $Target.machine) { throw 'Machine identity is required.' }
    if (-not [string]::Equals([string]$Source.machine,[string]$Target.machine,[StringComparison]::OrdinalIgnoreCase)) {
        throw ('Machine mismatch: source '+[string]$Source.machine+' / target '+[string]$Target.machine+'. No copying across machines.')
    }
    $sourceSlots=@($Source.pockets);$targetSlots=@($Target.pockets)
    if ($sourceSlots.Count -eq 0 -or $targetSlots.Count -eq 0) { throw 'One or both CAM documents have no verified pockets. Refusing automatic matching.' }
    $sourceIndex=@{};$targetIndex=@{}
    foreach ($slot in $sourceSlots) {
        $key=Get-TsmPocketSlotKey $slot
        if (-not $key -or $sourceIndex.ContainsKey($key)) { throw ('Duplicate or unnamed source pocket: '+$key) }
        $sourceIndex[$key]=$slot
    }
    foreach ($slot in $targetSlots) {
        $key=Get-TsmPocketSlotKey $slot
        if (-not $key -or $targetIndex.ContainsKey($key)) { throw ('Duplicate or unnamed destination pocket: '+$key) }
        $targetIndex[$key]=$slot
    }
    $rows=New-Object System.Collections.ArrayList
    $targetPdmIndex=@{}
    foreach ($slot in $targetSlots) {
        if(Test-TsmPocketVirtual $slot){continue}
        foreach ($tool in @(Get-TsmPocketToolEntries $slot)) {
            if ([string]$tool.toolPdmId) {
                $k=([string]$tool.toolPdmId).ToLowerInvariant()
                if (-not $targetPdmIndex.ContainsKey($k)) { $targetPdmIndex[$k]=@() }
                $targetPdmIndex[$k]=@($targetPdmIndex[$k])+@(Get-TsmPocketSlotKey $slot)
            }
        }
    }
    foreach ($slot in $sourceSlots) {
        $key=Get-TsmPocketSlotKey $slot
        $dest=$null
        if ($targetIndex.ContainsKey($key)) { $dest=$targetIndex[$key] }
        $sourceTools=@(Get-TsmPocketToolEntries $slot)
        $targetTools=@();if($null -ne $dest){$targetTools=@(Get-TsmPocketToolEntries $dest)}
        $sourceCount=[int]$slot.toolCount
        $targetCount=if($null -ne $dest){[int]$dest.toolCount}else{0}
        $srcPdm=if($sourceCount -eq 1 -and $sourceTools.Count -eq 1){[string]$sourceTools[0].toolPdmId}else{''}
        $dstPdm=if($targetCount -eq 1 -and $targetTools.Count -eq 1){[string]$targetTools[0].toolPdmId}else{''}
        $action='Keep';$reason=''
        $isAmbiguous=([bool]$slot.pocketAmbiguous -or ($null -ne $dest -and [bool]$dest.pocketAmbiguous))
        if ($null -eq $dest) { $action='Blocked';$reason='Pocket not found in destination machine' }
        elseif ($isAmbiguous) { $action='Blocked';$reason='Pocket names are duplicated; native sub-pocket mapping needs verification' }
        elseif ($sourceCount -gt 1 -or $targetCount -gt 1) {
            # A turret station can hold several distinct cutting tools. Retain
            # the full list and compare its PDM multiset, never only tool #1.
            $srcIds=@($sourceTools|ForEach-Object {[string]$_.toolPdmId}|Sort-Object)
            $dstIds=@($targetTools|ForEach-Object {[string]$_.toolPdmId}|Sort-Object)
            $verified=($srcIds.Count -eq $sourceCount -and $dstIds.Count -eq $targetCount)
            foreach($id in (@($srcIds)+@($dstIds))){if(-not $id){$verified=$false}}
            if ($verified -and $sourceCount -eq $targetCount -and
                [string]::Equals(($srcIds -join [char]31),($dstIds -join [char]31),[StringComparison]::OrdinalIgnoreCase)) {
                $action='Review';$reason=('{0} tools have matching PDM identities; mounting positions/orientation NOT verified' -f $sourceCount)
            } elseif ($sourceCount -eq 0) {
                $action='Keep';$reason='Multiple destination tools retained; no source tools'
            } elseif ($targetCount -eq 0) {
                $action='Blocked';$reason='Multi-tool holder: individual mounting positions not verified (no automatic add)'
            } else {
                $action='Conflict';$reason='Different tools in a multi-tool station; compare each mounting position manually'
            }
        }
        elseif (-not $srcPdm -and $sourceCount -gt 0) { $action='Blocked';$reason='Source tool has no verified PDM identity' }
        elseif (-not $dstPdm -and $targetCount -gt 0) { $action='Review';$reason='Occupied destination: native PDM identity unavailable (not a proven conflict)' }
        elseif (-not $srcPdm) { $action='Keep';$reason='No source tool; destination untouched' }
        elseif ($dstPdm -and [string]::Equals($srcPdm,$dstPdm,[StringComparison]::OrdinalIgnoreCase)) { $comparison=Get-TsmPocketIdentityComparison $sourceTools[0] $targetTools[0];$action=$comparison.Action;$reason=$comparison.Reason }
        elseif ($dstPdm) { $action='Conflict';$reason='Different tool occupies the target pocket' }
        elseif ($targetPdmIndex.ContainsKey($srcPdm.ToLowerInvariant())) { $action='Conflict';$reason='Same tool already mounted elsewhere in destination' }
        else { $action='Add';$reason='Destination pocket empty; source tool has a verified PDM identity' }
        $logical=@((@($sourceTools)+@($targetTools)) | Where-Object { $_.logicalPosition } | ForEach-Object { [string]$_.logicalPosition } | Select-Object -Unique)
        $category=Get-TsmPocketCategory $slot $sourceTools
        $targetCategory=Get-TsmPocketCategory $dest @($targetTools)
        if($targetCategory -eq 'Virtual' -or $category -eq 'Virtual'){$category='Virtual'}
        elseif($category -eq 'Unknown'){$category=$targetCategory}
        $displaySlot=Get-TsmPocketCompactLabel $slot $logical $category
        # Explicit inconsistent occurrence positions cannot be treated as a match.
        if($sourceCount -eq 1 -and $targetCount -eq 1 -and $logical.Count -gt 1){$action='Review';$reason='Physical pocket labels match but native CAM T/P positions differ.'}
        $isVirtual=($category -eq 'Virtual');$isTurret=($category -eq 'Turret')
        if($isVirtual){$action='Review';$reason='Virtual magazine - diagnostic only; not a physical transfer destination.'}
        [void]$rows.Add([pscustomobject]@{
            Slot=$key;DisplaySlot=$displaySlot;SourceTool=(Format-TsmPocketToolSummary $sourceTools $sourceCount);SourcePdmId=$srcPdm
            TargetTool=(Format-TsmPocketToolSummary $targetTools $targetCount);TargetPdmId=$dstPdm
            SourceCount=$sourceCount;TargetCount=$targetCount;TargetNativeToolKey=if($targetCount -eq 1 -and $targetTools.Count -eq 1){[string]$targetTools[0].nativeToolKey}else{''};SourceStickoutMm=if($sourceCount -eq 1 -and $sourceTools.Count -eq 1){$sourceTools[0].stickoutMm}else{$null};TargetStickoutMm=if($targetCount -eq 1 -and $targetTools.Count -eq 1){$targetTools[0].stickoutMm}else{$null};SourceIndexationDeg=if($sourceCount -eq 1 -and $sourceTools.Count -eq 1){$sourceTools[0].indexationDeg}else{$null};TargetIndexationDeg=if($targetCount -eq 1 -and $targetTools.Count -eq 1){$targetTools[0].indexationDeg}else{$null};SourceOrientationDeg=if($sourceCount -eq 1 -and $sourceTools.Count -eq 1){$sourceTools[0].orientationDeg}else{$null};TargetOrientationDeg=if($targetCount -eq 1 -and $targetTools.Count -eq 1){$targetTools[0].orientationDeg}else{$null};SourceInclinationDeg=if($sourceCount -eq 1 -and $sourceTools.Count -eq 1){$sourceTools[0].inclinationDeg}else{$null};TargetInclinationDeg=if($targetCount -eq 1 -and $targetTools.Count -eq 1){$targetTools[0].inclinationDeg}else{$null};SourcePrecisePdmId=if($sourceCount -eq 1 -and $sourceTools.Count -eq 1){[string]$sourceTools[0].precisePdmId}else{''};IsVirtual=[bool]$isVirtual;IsTurret=[bool]$isTurret;Category=$category
            Action=$action;Reason=$reason
        })
    }
    foreach($slot in $targetSlots) {
        $key=Get-TsmPocketSlotKey $slot
        if(-not $sourceIndex.ContainsKey($key)){
            $targetTools=@(Get-TsmPocketToolEntries $slot)
            $logical=@($targetTools|Where-Object {$_.logicalPosition}|ForEach-Object {[string]$_.logicalPosition}|Select-Object -Unique)
            $category=Get-TsmPocketCategory $slot $targetTools
            $displaySlot=Get-TsmPocketCompactLabel $slot $logical $category
            [void]$rows.Add([pscustomobject]@{
                Slot=$key;DisplaySlot=$displaySlot;SourceTool='';SourcePdmId=''
                TargetTool=(Format-TsmPocketToolSummary $targetTools ([int]$slot.toolCount));TargetPdmId=if([int]$slot.toolCount -eq 1){[string]$slot.toolPdmId}else{''}
                SourceCount=0;TargetCount=[int]$slot.toolCount;TargetNativeToolKey=if([int]$slot.toolCount -eq 1 -and $targetTools.Count -eq 1){[string]$targetTools[0].nativeToolKey}else{''};IsVirtual=[bool](Test-TsmPocketVirtual $slot)
                IsTurret=($category -eq 'Turret');Category=$category
                Action=if($category -eq 'Virtual'){'Review'}else{'Keep'};Reason=if($category -eq 'Virtual'){'Virtual magazine - diagnostic only'}else{'Destination-only pocket; not removed'}
            })
        }
    }
    foreach($unlocatedRow in @(Get-TsmPocketUnlocatedReviewRows $Source $Target)) {
        [void]$rows.Add($unlocatedRow)
    }
    # Attach a read-only desired action. Conflicts stay conflicts, and a
    # catalogue ID repeated at several stations is never an automatic move.
    $result=@($rows.ToArray())
    foreach($r in $result){
        $proposal='';$from=''
        if(-not $r.IsVirtual -and [int]$r.SourceCount -eq 1 -and [string]$r.SourcePdmId -and [string]$r.Slot -notlike 'UNLOCATED*' -and [string]$r.Action -notin @('Blocked','Match','Keep')){
            $elsewhere=@($result|Where-Object {$_.Slot -ne $r.Slot -and -not $_.IsVirtual -and $_.TargetCount -eq 1 -and $_.TargetPdmId -eq $r.SourcePdmId})
            $masterCopies=@($result|Where-Object {-not $_.IsVirtual -and $_.SourceCount -eq 1 -and $_.SourcePdmId -eq $r.SourcePdmId})
            if($r.Action -eq 'Adjust'){$proposal='Adjust mounting'}
            elseif($r.SourcePdmId -eq $r.TargetPdmId){$proposal=''}
            elseif($elsewhere.Count -eq 1 -and $masterCopies.Count -eq 1 -and ($elsewhere[0].SourceCount -eq 0 -or ($elsewhere[0].SourcePdmId -and $elsewhere[0].SourcePdmId -ne $r.SourcePdmId))){$proposal='Move / reassign';$from=[string]$elsewhere[0].Slot}
            elseif($r.TargetCount -eq 0){$proposal='Add';if($masterCopies.Count -gt 1 -and $elsewhere.Count -gt 0){$r.Action='Add';$r.Reason='Master requires an additional mounted instance at this empty pocket (not a move).'}}
            elseif($r.TargetPdmId){$proposal='Replace / reassign'}
        }
        $r|Add-Member -NotePropertyName Proposal -NotePropertyValue $proposal -Force
        $r|Add-Member -NotePropertyName MoveFrom -NotePropertyValue $from -Force
        if($proposal){$r.Reason=[string]$r.Reason+' | Plan: '+$proposal}
    }
    return $result
}


# Deterministic visual order for turret stations. This is NOT pocket identity:
# Native logical position first; raw physical POT numbers sort independently.
# Never subtract a D correction-number prefix from a physical pocket.
# CAM instances missing from native pockets keep their UNLOCATED/Review status.
function Get-TsmPocketDisplaySortKey {
    param($Row)
    if ($null -eq $Row) { return '999999|99|999999|ZZZ' }
    $slot=if([string]$Row.DisplaySlot){[string]$Row.DisplaySlot}else{[string]$Row.Slot}
    $station=999999;$position=999999;$kind=8
    $tp=[regex]::Match($slot,'(?i)\bT\s*0*([1-9]\d{0,5})\s*[-/]\s*P\s*0*([1-9]\d{0,5})\b')
    $plainT=[regex]::Match($slot,'(?i)\bT\s*0*([1-9]\d{0,5})\b')
    $pot=[regex]::Match($slot,'(?i)\bPOT\s*0*([1-9]\d{0,5})\b')
    $p=[regex]::Match($slot,'(?i)\bP\s*0*([1-9]\d{0,5})\b')
    if ($tp.Success) {
        $station=[int]$tp.Groups[1].Value
        $position=[int]$tp.Groups[2].Value
        $kind=0
    } elseif ($plainT.Success) {
        $station=[int]$plainT.Groups[1].Value;$position=0;$kind=0
    } elseif ($pot.Success) {
        $station=[int]$pot.Groups[1].Value;$position=0;$kind=1
    } elseif ($p.Success) {
        $station=[int]$p.Groups[1].Value
        $position=0;$kind=1
    }
    if (([string]$Row.Slot).StartsWith('UNLOCATED /',[StringComparison]::OrdinalIgnoreCase)) {
        $hint=([string]$Row.DisplaySlot)+' '+([string]$Row.SourceTool)+' '+([string]$Row.TargetTool)
        $t=[regex]::Match($hint,'(?i)^\s*T\s*0*([1-9]\d{0,5})\b')
        if($t.Success){$station=[int]$t.Groups[1].Value}
        else{$station=999998}
        $kind=2
        $index=[regex]::Match([string]$Row.Slot,'#\s*([0-9]{1,6})\b')
        if($index.Success){$position=[int]$index.Groups[1].Value}
        else{$position=999999}
    }
    # Stable tie-breaker makes sorting deterministic across PDM enumeration runs.
    return ('{0:D6}|{1:D2}|{2:D6}|{3}' -f $station,$kind,$position,$slot.ToUpperInvariant())
}

# Pure, read-only queue planning. Do not change CAM, magazine or machine data.
# Only verified empty destination slots can be selected; conflicts never auto-apply.
function New-TsmPocketTransferPlan {
    param($Source,$Target,[object[]]$Rows,[string[]]$SelectedSlots)
    if ($null -eq $Source -or $null -eq $Target) { throw 'Compare source and target before building a plan.' }
    if (-not [string]$Source.machine -or -not [string]$Target.machine -or
        -not [string]::Equals([string]$Source.machine,[string]$Target.machine,[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Source and destination machine identity mismatch.'
    }
    if (-not [string]$Source.camPdmId -or -not [string]$Target.camPdmId -or
        [string]::Equals([string]$Source.camPdmId,[string]$Target.camPdmId,[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Two different, verified CAM PDM identities are required.'
    }
    # An unlocated destination tool might occupy what appears to be an empty
    # pocket; do not even prepare an actionable-looking automatic Add plan.
    if (@($Target.unlocatedTools | Where-Object { $null -ne $_ }).Count -gt 0 -or
        ([string]$Target.inventoryCoverage -and [string]$Target.inventoryCoverage -ne 'Complete')) {
        throw 'Destination has unlocated tools or incomplete tool inventory. Verify all turret positions before queuing additions.'
    }
    $available=@{}
    foreach ($r in @($Rows)) {
        $slot=[string]$r.Slot
        if (-not $slot -or $available.ContainsKey($slot)) { throw 'Ambiguous or duplicate pocket in comparison.' }
        $available[$slot]=$r
    }
    $requested=@{};$items=New-Object System.Collections.ArrayList
    foreach($slot in @($SelectedSlots)) {
        $key=[string]$slot
        if (-not $key -or $requested.ContainsKey($key)) { continue }
        $requested[$key]=$true
        if (-not $available.ContainsKey($key)) { throw ('Unknown pocket in selection: ' + $key) }
        $r=$available[$key]
        if ([bool]$r.IsVirtual -or [string]$r.Action -ne 'Add' -or -not [string]$r.SourcePdmId -or [string]$r.TargetPdmId -or
            ($null -ne $r.PSObject.Properties['PhysicalPocketVerified'] -and -not [bool]$r.PhysicalPocketVerified)) {
            throw ('Pocket is not eligible for a safe addition: ' + $key + ' (' + [string]$r.Action + ')')
        }
        [void]$items.Add([ordered]@{pocket=$key;toolPdmId=[string]$r.SourcePdmId;toolName=[string]$r.SourceTool;operation='AddToEmptyPocket'})
    }
    if ($items.Count -lt 1) { throw 'Choose at least one empty, verified pocket.' }
    return [ordered]@{
        schema='tsm-pocket-transfer-plan-v1';status='PREVIEW_NOT_APPLIED'
        createdUtc=[DateTime]::UtcNow.ToString('o')
        machine=[string]$Source.machine
        sourceProject=[string]$Source.project;sourceCam=[string]$Source.cam;sourceCamPdmId=[string]$Source.camPdmId
        targetProject=[string]$Target.project;targetCam=[string]$Target.cam;targetCamPdmId=[string]$Target.camPdmId
        additions=@($items.ToArray())
    }
}

# Planning is not execution. A draft can be queued despite unresolved physical
# ownership; it can never be passed to the verified-add plan or applied.
function New-TsmPocketMasterDraft {
    param($Source,$Target,[object[]]$Rows,[string[]]$SelectedSlots)
    if(-not $Source.machine -or $Source.machine -ne $Target.machine -or -not $Source.camPdmId -or -not $Target.camPdmId -or $Source.camPdmId -eq $Target.camPdmId){throw 'Choose two different CAMs on the same machine.'}
    $items=@()
    foreach($key in @($SelectedSlots|Select-Object -Unique)){
        $matches=@($Rows|Where-Object {$_.Slot -eq $key})
        if($matches.Count -ne 1 -or -not $matches[0].Proposal -or $matches[0].IsVirtual){throw ('Not eligible for a master draft: '+$key)}
        $r=$matches[0]
        $items+= [ordered]@{pocket=$key;position=$r.DisplaySlot;toolPdmId=$r.SourcePdmId;toolName=$r.SourceTool;currentToolPdmId=$r.TargetPdmId;currentTool=$r.TargetTool;operation=$r.Proposal;moveFrom=$r.MoveFrom;desiredStickoutMm=$r.SourceStickoutMm;currentStickoutMm=$r.TargetStickoutMm;desiredIndexationDeg=$r.SourceIndexationDeg;currentIndexationDeg=$r.TargetIndexationDeg;desiredOrientationDeg=$r.SourceOrientationDeg;currentOrientationDeg=$r.TargetOrientationDeg;desiredInclinationDeg=$r.SourceInclinationDeg;currentInclinationDeg=$r.TargetInclinationDeg;desiredPrecisePdmId=$r.SourcePrecisePdmId;reason=$r.Reason;requiresLiveVerification=$true}
    }
    if(-not $items.Count){throw 'Select a proposed change first.'}
    return [ordered]@{schema='tsm-master-sync-draft-v1';status='DRAFT_NOT_APPLIED';machine=$Source.machine;sourceCam=$Source.cam;sourceCamPdmId=$Source.camPdmId;targetCam=$Target.cam;targetCamPdmId=$Target.camPdmId;changes=$items}
}


# Explicit live add only. The draft is never executable. A fresh comparison
# and native pocket identities are required; the previous global gate is intact.
function Get-TsmVerifiedAddCandidate {
    param($Source,$Target,[object[]]$Rows,[string]$Slot)
    $null=New-TsmPocketTransferPlan $Source $Target $Rows @($Slot)
    if(-not (Test-TsmPocketAutomaticAddCapacity $Source $Target)){throw 'Large inventory: automatic Add is not yet validated above 256 physical / 1024 total pockets. Comparison and manual editor only.'}
    if($Source.inventoryCoverage -ne 'Complete' -or $Target.inventoryCoverage -ne 'Complete' -or
       @($Source.inventoryReadFailures|Where-Object {$_}).Count -or @($Target.inventoryReadFailures|Where-Object {$_}).Count -or
       $Source.virtualInventoryStatus -ne 'Enumerated' -or $Target.virtualInventoryStatus -ne 'Enumerated'){throw 'Incomplete live inventory; no Add.'}
    $sp=@($Source.pockets|Where-Object {(Get-TsmPocketSlotKey $_) -eq $Slot})
    $tp=@($Target.pockets|Where-Object {(Get-TsmPocketSlotKey $_) -eq $Slot})
    if($sp.Count -ne 1 -or $tp.Count -ne 1 -or $sp[0].pocketAmbiguous -or $tp[0].pocketAmbiguous -or
       (Test-TsmPocketVirtual $sp[0]) -or (Test-TsmPocketVirtual $tp[0]) -or
       $sp[0].carrierKind -notin @('toolholder','magazine') -or $tp[0].carrierKind -ne $sp[0].carrierKind -or
       -not $sp[0].nativePocketKey -or -not $tp[0].nativePocketKey -or -not $sp[0].nativeCarrierKey -or -not $tp[0].nativeCarrierKey -or
       $sp[0].toolCount -ne 1 -or $tp[0].toolCount -ne 0 -or @($tp[0].tools).Count -ne 0){throw 'Native physical pocket cannot be verified.'}
    $tools=@(Get-TsmPocketToolEntries $sp[0]);$r=@($Rows|Where-Object {$_.Slot -eq $Slot})[0]
    if($tools.Count -ne 1 -or -not $tools[0].nativeToolKey -or -not $tools[0].toolPdmId -or
       $tools[0].toolPdmId -ne $r.SourcePdmId -or
       -not $tools[0].precisePdmId -or $null -eq $tools[0].stickoutMm){throw 'Source native position, revision or mounting length unavailable.'}
    foreach($field in @('indexationDeg','orientationDeg','inclinationDeg')){
        if(-not (Test-TsmMountAngleMatches $tools[0].$field $tools[0].$field)){throw ('Master mounting angle unavailable: '+$field+'. Refresh the live inventory.')}
    }
    if(@($Target.camInventory|Where-Object {$_.toolPdmId -eq $tools[0].toolPdmId}).Count){throw 'Existing destination PDM instance; use native copy or Move instead of library Add.'}
    $hasLogical=([bool]$tools[0].logicalPosition -and [bool]$tools[0].logicalCarrier)
    if(-not $hasLogical){
        # Magazine stations are natively addressable without a turret T/P label.
        if($sp[0].carrierKind -ne 'magazine' -or $tools[0].logicalPosition -or $tools[0].logicalCarrier){throw 'Source native logical position unavailable outside a verified magazine.'}
        if(@($Source.unlocatedTools|Where-Object {$_}).Count){throw 'Source has unlocated tools; no magazine Add.'}
        $records=@($Source.camInventory|Where-Object {$_.nativeToolKey -eq $tools[0].nativeToolKey -and $_.toolPdmId -eq $tools[0].toolPdmId -and $_.precisePdmId -eq $tools[0].precisePdmId})
        if($records.Count -ne 1){throw 'Magazine tool occurrence not uniquely verified in source inventory.'}
        if(@($Target.camInventory|Where-Object {$_.toolPdmId -eq $tools[0].toolPdmId}).Count){throw 'Master magazine tool already exists in destination; review instead.'}
    }else{
        $samePosition=@($Target.camInventory|Where-Object {$_.logicalPosition -eq $tools[0].logicalPosition -and $_.logicalCarrier -eq $tools[0].logicalCarrier})
        if($samePosition.Count){throw 'Destination native logical position is already occupied.'}
    }
    return [pscustomobject]@{SourcePocket=$sp[0];TargetPocket=$tp[0];Tool=$tools[0]}
}
# Index one live document enumeration per verification phase. Never reuse across mutation boundaries.
function New-TsmNativeElementIndex {
    param($Document)
    $index=@{}
    foreach($element in @($script:Elements.GetElements($Document))){
        if($null -eq $element -or $element.IsEmpty -or -not $element.DocumentId.Equals($Document)){continue}
        $key=[string](Get-CamElementCacheKey $element)
        if(-not $key){continue}
        if($index.ContainsKey($key)){$index[$key]=$null}else{$index[$key]=$element}
    }
    return $index
}
function Get-TsmIndexedNativeElement {
    param([hashtable]$Index,[string]$Key)
    if(-not $Key -or -not $Index.ContainsKey($Key) -or $null -eq $Index[$Key]){throw ('Cannot uniquely resolve native element '+$Key)}
    return $Index[$Key]
}
function Get-TsmAddNativeElement {
    param($Document,[string]$Key)
    return (Get-TsmIndexedNativeElement (New-TsmNativeElementIndex $Document) $Key)
}
function Get-TsmAddPocket {
    param($Document,$Record,$Api)
    $p=Get-TsmAddNativeElement $Document ([string]$Record.nativePocketKey)
    if(-not $Api.IsPocket($p) -or (Safe-CamName $p) -ne $Record.pocket){throw 'Physical pocket identity changed.'}
    $owner=$script:Elements.GetOwner($p)
    if($null -eq $owner -or $owner.IsEmpty -or (Get-CamElementCacheKey $owner) -ne $Record.nativeCarrierKey){throw 'Physical pocket owner changed.'}
    return $p
}
function Get-TsmAddOperationLinks {
    param($Document)
    $links=@()
    foreach($op in @($script:CamOperations.GetOperations($Document))){
        $ex=To-CamExId $op
        if($null -eq $ex){throw 'Cannot verify destination operation tool links.'}
        $t=$script:CamOperations.GetTool($ex)
        $key=if($null -ne $t -and -not $t.IsEmpty){[string](Get-CamElementCacheKey $t)}else{''}
        $links+=([string](Get-CamElementCacheKey $op)+'='+$key)
    }
    return ($links -join [char]31)
}
function Get-TsmAddPocketFingerprint {
    param($Document,$Setup,$Api,[string]$ExceptKey='')
    $records=@()
    $index=New-TsmNativeElementIndex $Document
    foreach($record in @($Setup.pockets)){
        if($record.nativePocketKey -eq $ExceptKey){continue}
        $p=Get-TsmIndexedNativeElement $index ([string]$record.nativePocketKey)
        if(-not $Api.IsPocket($p)){throw 'Pocket inventory changed.'}
        $keys=@($Api.GetTool($p)|Where-Object {$null -ne $_ -and -not $_.IsEmpty}|ForEach-Object {[string](Get-CamElementCacheKey $_)}|Sort-Object)
        $records+=([string]$record.nativePocketKey+':'+($keys -join ','))
    }
    return ($records -join [char]31)
}
# Only the exact native mounted-tool shank output is eligible. Never write
# catalogue geometry, gauge length, or a guessed articulation parameter.
function Test-TsmAddStickoutMatches {
    param($Actual,$Expected)
    if($null -eq $Actual -or $null -eq $Expected){return $false}
    $a=[double]$Actual;$b=[double]$Expected
    return (-not [double]::IsNaN($a) -and -not [double]::IsInfinity($a) -and -not [double]::IsNaN($b) -and -not [double]::IsInfinity($b) -and [Math]::Abs($a-$b) -le 0.01)
}
function Assert-TsmAddLoadedIdentity {
    param($Evidence,$Master)
    if($Evidence.toolPdmId -ne $Master.toolPdmId){throw 'Loaded tool PDM differs from master.'}
    if($Evidence.precisePdmId -ne $Master.precisePdmId){throw ('Loaded revision differs: actual '+$Evidence.precisePdmId+' / master '+$Master.precisePdmId)}
    if($Evidence.logicalPosition -ne $Master.logicalPosition -or $Evidence.logicalCarrier -ne $Master.logicalCarrier){throw ('Loaded position differs: actual '+$Evidence.logicalCarrier+'/'+$Evidence.logicalPosition+' / master '+$Master.logicalCarrier+'/'+$Master.logicalPosition)}
}
# ShankDistance is calculated, not an articulation command. Never write it.
function Assert-TsmAddStickoutSupported {
    param($Actual,$Expected)
    if(-not (Test-TsmAddStickoutMatches $Actual $Expected)){
        throw ('Measured stick-out differs: loaded '+$Actual+' mm / master '+$Expected+' mm. The CAM assembly articulation must be adjusted, not ShankDistance. No verified articulation setter yet. Rolling back. Use Export mounting diagnostic.')
    }
}
# Mounted occurrence only. Do not write to a catalogue document.
function Set-TsmAddMountedAngle {
    param($Tool,[string]$Parameter,[double]$DesiredDegrees)
    if($Parameter -cnotin @('AngleIndexationOutil','AngleOrientationOutil','AngleInclinaisonOutil')){throw 'Unsupported mounting angle.'}
    if(-not (Test-TsmMountAngleMatches $DesiredDegrees $DesiredDegrees)){throw 'Invalid mounting angle.'}
    $ids=@($script:CamTools.GetParameters($Tool)|Where-Object {([string]$script:CamParameters.GetLocalizedName($_)) -ceq $Parameter})
    if($ids.Count -ne 1){throw ($Parameter+' not uniquely exposed (count '+$ids.Count+').')}
    $id=$ids[0];$name=[string]$script:CamParameters.GetFullName($id)
    $type=[string]$script:CamParameters.GetType($id);$readOnly=[bool]$script:CamParameters.IsReadOnly($id)
    if($readOnly -or $type -notmatch '(^|\.)Real$'){throw ($Parameter+' is not directly writable: '+$name+'; type='+$type+'; readOnly='+$readOnly)}
    $smart=New-CamSmartReal ([TopSolid.Kernel.Automating.UnitType]::Angle) ($DesiredDegrees*[Math]::PI/180.0)
    $null=$script:CamParameters.SetValue($id,$smart)
}
function Invoke-TsmVerifiedSingleAdd {
    param($SourceRow,$TargetRow,$PreviousSource,$PreviousTarget,[string]$Slot)
    $ErrorActionPreference='Stop'
    if($null -eq $SourceRow -or $null -eq $TargetRow -or $SourceRow.PdmId -ne $PreviousSource.camPdmId -or $TargetRow.PdmId -ne $PreviousTarget.camPdmId){throw 'CAM selection changed. Compare again.'}
    $watch=[Diagnostics.Stopwatch]::StartNew()
    Set-UiBusyMessage 'Rechecking master inventory'
    $source=Get-TsmPocketLiveSetup $SourceRow
    Write-Log ('Tool Sync Add master inventory: '+$watch.ElapsedMilliseconds+' ms') 'INFO'
    $sourceDoc=$script:Documents.GetDocument($SourceRow.IdObject)
    Set-UiBusyMessage 'Rechecking destination inventory'
    $target=Get-TsmPocketLiveSetup $TargetRow
    Write-Log ('Tool Sync Add destination inventory complete: '+$watch.ElapsedMilliseconds+' ms elapsed') 'INFO'
    $rows=@(Compare-TsmPocketSetups $source $target)
    $candidate=Get-TsmVerifiedAddCandidate $source $target $rows $Slot
    $old=Get-TsmVerifiedAddCandidate $PreviousSource $PreviousTarget @(Compare-TsmPocketSetups $PreviousSource $PreviousTarget) $Slot
    if($candidate.Tool.nativeToolKey -ne $old.Tool.nativeToolKey -or $candidate.Tool.toolPdmId -ne $old.Tool.toolPdmId -or
       $candidate.Tool.precisePdmId -ne $old.Tool.precisePdmId -or $candidate.Tool.logicalPosition -ne $old.Tool.logicalPosition -or
       $candidate.Tool.logicalCarrier -ne $old.Tool.logicalCarrier -or $candidate.SourcePocket.nativePocketKey -ne $old.SourcePocket.nativePocketKey -or $candidate.SourcePocket.nativeCarrierKey -ne $old.SourcePocket.nativeCarrierKey -or
       $candidate.Tool.stickoutMm -ne $old.Tool.stickoutMm -or $candidate.TargetPocket.nativePocketKey -ne $old.TargetPocket.nativePocketKey -or
       $candidate.TargetPocket.nativeCarrierKey -ne $old.TargetPocket.nativeCarrierKey){throw 'Setup changed since comparison. Compare again.'}
    foreach($field in @('indexationDeg','orientationDeg','inclinationDeg')){
        if(-not (Test-TsmMountAngleMatches $candidate.Tool.$field $old.Tool.$field)){throw ('Master '+$field+' changed since comparison. Compare again.')}
    }
    if([string]($script:Documents.GetPdmObject($sourceDoc)).Id -ne $source.camPdmId){throw 'Master document identity changed.'}
    $api=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Pockets
    $sourcePocket=Get-TsmAddPocket $sourceDoc $candidate.SourcePocket $api
    $sourceTools=@($api.GetTool($sourcePocket)|Where-Object {$null -ne $_ -and -not $_.IsEmpty})
    if($sourceTools.Count -ne 1 -or (Get-CamElementCacheKey $sourceTools[0]) -ne $candidate.Tool.nativeToolKey){throw 'Master native tool changed.'}
    $pdm=Resolve-CamPdmObjectId ($script:CamTools.GetPdmId($sourceTools[0]))
    if($null -eq $pdm -or [string]$pdm.Id -ne $candidate.Tool.toolPdmId){throw 'Master tool typed PDM cannot be resolved.'}
    $freshMaster=Get-TsmPocketLiveEvidence $sourceTools[0] ([string]$pdm.Id)
    Assert-TsmAddLoadedIdentity $freshMaster $candidate.Tool
    if(-not (Test-TsmAddStickoutMatches $freshMaster.stickoutMm $candidate.Tool.stickoutMm)){throw 'Master stick-out changed. Compare again.'}
    foreach($field in @('indexationDeg','orientationDeg','inclinationDeg')){if(-not (Test-TsmMountAngleMatches $freshMaster.$field $candidate.Tool.$field)){throw ('Master '+$field+' changed. Compare again.')}}
    $toolDoc=$script:Documents.GetDocument($pdm)
    if($null -eq $toolDoc -or $toolDoc.IsEmpty -or [string]($script:Documents.GetPdmObject($toolDoc)).Id -ne $candidate.Tool.toolPdmId){throw 'Master catalogue document cannot be resolved.'}
    $doc=$script:Documents.GetDocument($TargetRow.IdObject)
    $script:Documents.Open([ref]$doc)
    if([string]($script:Documents.GetPdmObject($doc)).Id -ne $target.camPdmId -or -not $script:CamDocuments.IsCam($doc)){throw 'Destination CAM identity changed.'}
    Set-UiBusyMessage 'Checking existing operation links and pocket contents'
    $links=Get-TsmAddOperationLinks $doc
    $otherPockets=Get-TsmAddPocketFingerprint $doc $target $api $candidate.TargetPocket.nativePocketKey
    $started=$false
    try{
        if(-not $script:Application.StartModification('Tool Sync - add one verified master tool',$true)){throw 'TopSolid refused the modification.'}
        $started=$true
        $script:Documents.EnsureIsDirty([ref]$doc)
        if([string]($script:Documents.GetPdmObject($doc)).Id -ne $target.camPdmId){throw 'Dirty document is not the selected destination.'}
        $pocket=Get-TsmAddPocket $doc $candidate.TargetPocket $api
        if(@($api.GetTool($pocket)|Where-Object {$null -ne $_ -and -not $_.IsEmpty}).Count){throw 'Destination pocket no longer empty.'}
        if((Get-TsmAddOperationLinks $doc) -cne $links -or (Get-TsmAddPocketFingerprint $doc $target $api $candidate.TargetPocket.nativePocketKey) -cne $otherPockets){throw 'Destination changed before loading.'}
        Write-Log ('Tool Sync Add preflight complete: '+$watch.ElapsedMilliseconds+' ms elapsed') 'INFO'
        Set-UiBusyMessage 'Loading tool in TopSolid'
        $loaded=@($api.LoadToolInPocket($toolDoc,$pocket)|Where-Object {$null -ne $_ -and -not $_.IsEmpty})
        Write-Log ('Tool Sync Add native load returned: '+$watch.ElapsedMilliseconds+' ms elapsed') 'INFO'
        Set-UiBusyMessage 'Verifying mounted tool and existing pockets'
        $actual=@($api.GetTool($pocket)|Where-Object {$null -ne $_ -and -not $_.IsEmpty})
        if($loaded.Count -ne 1 -or $actual.Count -ne 1 -or (Get-CamElementCacheKey $loaded[0]) -ne (Get-CamElementCacheKey $actual[0])){throw 'Native load/readback did not return exactly one tool.'}
        $actualPdm=Resolve-CamPdmObjectId ($script:CamTools.GetPdmId($actual[0]))
        if($null -eq $actualPdm -or [string]$actualPdm.Id -ne $candidate.Tool.toolPdmId){throw 'Loaded tool PDM does not match master.'}
        $e=Get-TsmPocketLiveEvidence $actual[0] ([string]$actualPdm.Id)
        Assert-TsmAddLoadedIdentity $e $candidate.Tool
        $initialStickout=$e.stickoutMm
        # Read each angle afresh: changing indexing may affect another mounted parameter.
        foreach($angle in @(@{Field='indexationDeg';Parameter='AngleIndexationOutil'},@{Field='orientationDeg';Parameter='AngleOrientationOutil'},@{Field='inclinationDeg';Parameter='AngleInclinaisonOutil'})){
            $field=$angle.Field
            $e=Get-TsmPocketLiveEvidence $actual[0] ([string]$actualPdm.Id)
            Assert-TsmAddLoadedIdentity $e $candidate.Tool
            if(-not (Test-TsmMountAngleMatches $e.$field $candidate.Tool.$field)){
                try{Set-TsmAddMountedAngle $actual[0] $angle.Parameter ([double]$candidate.Tool.$field)}catch{throw ($angle.Parameter+' adjustment failed (actual '+$e.$field+'° / master '+$candidate.Tool.$field+'°): '+$_.Exception.Message)}
            }
        }
        # Re-read the mounted occurrence after the optional adjustment, not the catalogue.
        $pocket=Get-TsmAddPocket $doc $candidate.TargetPocket $api
        $after=@($api.GetTool($pocket)|Where-Object {$null -ne $_ -and -not $_.IsEmpty})
        if($after.Count -ne 1 -or (Get-CamElementCacheKey $after[0]) -ne (Get-CamElementCacheKey $actual[0])){throw 'Mounted instance changed during adjustment.'}
        $afterPdm=Resolve-CamPdmObjectId ($script:CamTools.GetPdmId($after[0]))
        if($null -eq $afterPdm -or [string]$afterPdm.Id -ne $candidate.Tool.toolPdmId){throw 'Mounted PDM changed during adjustment.'}
        $e=Get-TsmPocketLiveEvidence $after[0] ([string]$afterPdm.Id)
        Assert-TsmAddLoadedIdentity $e $candidate.Tool
        Assert-TsmAddStickoutSupported $e.stickoutMm $candidate.Tool.stickoutMm
        foreach($field in @('indexationDeg','orientationDeg','inclinationDeg')){
            if(-not (Test-TsmMountAngleMatches $e.$field $candidate.Tool.$field)){throw ($field+' readback differs: actual '+$e.$field+'° / master '+$candidate.Tool.$field+'°; rolling back.')}
        }
        if((Get-TsmAddOperationLinks $doc) -cne $links -or (Get-TsmAddPocketFingerprint $doc $target $api $candidate.TargetPocket.nativePocketKey) -cne $otherPockets){throw 'Existing destination operation links or other pockets changed; rolling back.'}
        Set-UiBusyMessage 'Committing verified tool addition in CAM'
        $script:Application.EndModification($true,$true);$started=$false
        Write-Log ('Tool Sync Add committed: '+$watch.ElapsedMilliseconds+' ms elapsed') 'INFO'
        # No automatic save, postprocessing or NC execution. Operator validates and saves manually.
        return ('Added '+$candidate.TargetPocket.pocket+' '+$candidate.Tool.toolName+' to destination CAM. Not automatically saved. Verify in TopSolid.')
    }catch{
        $failure=$_.Exception.Message
        if($started){try{$script:Application.EndModification($false,$false)}catch{throw ('Add failed; rollback could not be confirmed. Inspect destination immediately. '+$failure+' | '+$_.Exception.Message)}}
        throw $failure
    }
}

function Save-TsmPocketTransferPlan {
    param($Plan)
    if ($null -eq $Plan -or -not (([string]$Plan.schema -eq 'tsm-pocket-transfer-plan-v1' -and [string]$Plan.status -eq 'PREVIEW_NOT_APPLIED' -and @($Plan.additions).Count -gt 0) -or ([string]$Plan.schema -eq 'tsm-master-sync-draft-v1' -and [string]$Plan.status -eq 'DRAFT_NOT_APPLIED' -and @($Plan.changes).Count -gt 0))) {
        throw 'A non-empty, unapplied transfer plan is required.'
    }
    $folder=$script:TsmPocketSetupFolder
    if(-not (Test-Path -LiteralPath $folder -PathType Container)){[void][IO.Directory]::CreateDirectory($folder)}
    $dialog=New-Object System.Windows.Forms.SaveFileDialog
    $dialog.Title='Save pocket transfer plan (preview ONLY)'
    $dialog.Filter='Transfer plan (*.json)|*.json';$dialog.InitialDirectory=$folder
    $dialog.DefaultExt='json';$dialog.AddExtension=$true;$dialog.OverwritePrompt=$true
    $base=[regex]::Replace(([string]$Plan.machine+'-'+[string]$Plan.targetCam),'[^a-zA-Z0-9_-]+','_')
    $dialog.FileName=($base+'-transfer-plan-'+(Get-Date -Format 'yyyyMMdd-HHmm')+'.json')
    if($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){return ''}
    [IO.File]::WriteAllText($dialog.FileName,(ConvertTo-Json -InputObject $Plan -Depth 10),(New-Object Text.UTF8Encoding($false)))
    return [string]$dialog.FileName
}

# Capture native owner chains without guessing physical positions or changing CAM.
function Get-TsmPocketOwnerTrace {
    param($Element)
    $chain=New-Object System.Collections.ArrayList
    $seen=@{};$current=$Element
    for($i=0;$i -lt 8;$i++){
        if($null -eq $current -or $current.IsEmpty){break}
        $key=[string](Get-CamElementCacheKey $current)
        if(-not $key -or $seen.ContainsKey($key)){break}
        $seen[$key]=$true
        $isPocket=$null;$errorText=''
        try{$isPocket=[bool]([TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Pockets.IsPocket($current))}catch{$errorText=$_.Exception.Message}
        $entry=[pscustomobject]@{nativeKey=$key;name=(Safe-CamName $current);isPocket=$isPocket;error=$errorText}
        [void]$chain.Add($entry)
        try{$current=$script:Elements.GetOwner($current)}catch{$entry.error=([string]$entry.error+' | Owner: '+$_.Exception.Message);break}
    }
    return @($chain.ToArray())
}
# Read-only mounting evidence. No guessed setters, no library edits.
function Get-TsmMountParameterDiagnostic {
    param($ParameterId)
    $record=[ordered]@{name='';fullName='';type='';readOnly=$null;display='';invariant='';errors=@()}
    try{$record.name=[string]$script:CamParameters.GetLocalizedName($ParameterId)}catch{$record.errors+=@('name: '+$_.Exception.Message)}
    try{$record.fullName=[string]$script:CamParameters.GetFullName($ParameterId)}catch{$record.errors+=@('fullName: '+$_.Exception.Message)}
    try{$record.type=[string]$script:CamParameters.GetType($ParameterId)}catch{$record.errors+=@('type: '+$_.Exception.Message)}
    try{$record.readOnly=[bool]$script:CamParameters.IsReadOnly($ParameterId)}catch{$record.errors+=@('readOnly: '+$_.Exception.Message)}
    try{$record.display=[string]$script:CamParameters.ToStringValue($ParameterId)}catch{$record.errors+=@('display: '+$_.Exception.Message)}
    try{$record.invariant=[string]$script:CamParameters.ToInvariantStringValue($ParameterId)}catch{$record.errors+=@('invariant: '+$_.Exception.Message)}
    return [pscustomobject]$record
}
# Read the actual joint-driving element and its parent operation, not Tool.ShankDistance.
# All calls below are getters. A missing or unsupported value stays explicitly unknown.
function Get-TsmJointElementEvidence {
    param($Element)
    $record=[ordered]@{nativeKey=[string](Get-CamElementCacheKey $Element);name=(Safe-CamName $Element);nativeType='';modifiable=$null;ownerTrace=@(Get-TsmPocketOwnerTrace $Element);parentKey='';parentName='';constituents=@();properties=@();camParameters=@();errors=@()}
    try{$record.nativeType=[string]$script:Elements.GetTypeFullName($Element)}catch{$record.errors+=@('native type: '+$_.Exception.Message)}
    try{$record.modifiable=[bool]$script:Elements.IsModifiable($Element)}catch{$record.errors+=@('modifiable: '+$_.Exception.Message)}
    try{
        $parent=$script:Elements.GetParent($Element)
        if($null -ne $parent -and -not $parent.IsEmpty){$record.parentKey=[string](Get-CamElementCacheKey $parent);$record.parentName=Safe-CamName $parent}
    }catch{$record.errors+=@('parent: '+$_.Exception.Message)}
    try{
        foreach($child in @($script:Elements.GetConstituents($Element))){
            if($null -ne $child -and -not $child.IsEmpty){$record.constituents+=@([pscustomobject]@{nativeKey=[string](Get-CamElementCacheKey $child);name=(Safe-CamName $child)})}
        }
    }catch{$record.errors+=@('constituents: '+$_.Exception.Message)}
    try{
        foreach($fullName in @($script:Elements.GetProperties($Element))){
            $name=[string]$fullName
            $prop=[ordered]@{fullName=$name;localizedName='';type='';raw=$null;unitType='';unitSymbol='';status='NotRead';errors=@()}
            try{$prop.localizedName=[string]$script:Elements.GetPropertyLocalizedName($Element,$name)}catch{$prop.errors+=@('localized name: '+$_.Exception.Message)}
            try{
                $prop.type=[string]$script:Elements.GetPropertyType($Element,$name)
                switch($prop.type){
                    'Real' {
                        $prop.raw=[double]$script:Elements.GetPropertyRealValue($Element,$name);$prop.status='Read'
                        try{$unit=[TopSolid.Kernel.Automating.UnitType]0;$symbol='';$script:Elements.GetPropertyRealUnit($Element,$name,[ref]$unit,[ref]$symbol);$prop.unitType=[string]$unit;$prop.unitSymbol=$symbol}catch{$prop.errors+=@('unit: '+$_.Exception.Message)}
                    }
                    'Integer' {$prop.raw=[int]$script:Elements.GetPropertyIntegerValue($Element,$name);$prop.status='Read'}
                    'Boolean' {$prop.raw=[bool]$script:Elements.GetPropertyBooleanValue($Element,$name);$prop.status='Read'}
                    'Text' {$prop.raw=[string]$script:Elements.GetPropertyTextValue($Element,$name);$prop.status='Read'}
                    default {$prop.status='UnsupportedType'}
                }
            }catch{$prop.status='ReadFailed';$prop.errors+=@($_.Exception.Message)}
            $record.properties+=@([pscustomobject]$prop)
        }
    }catch{$record.errors+=@('property enumeration: '+$_.Exception.Message)}
    try{
        $ex=To-CamExId $Element
        if($null -eq $ex){throw 'ElementExId conversion unavailable'}
        foreach($parameter in @($script:CamParameters.GetParameters($ex))){$record.camParameters+=@(Get-TsmMountParameterDiagnostic $parameter)}
    }catch{$record.errors+=@('CAM parameters: '+$_.Exception.Message)}
    return [pscustomobject]$record
}
function Test-TsmMountJointCandidateName {
    param([string]$Name)
    return ($Name -match '(?i)pilotage de liaison|joint driving|glissi[eè]re\s*\d|prismatic\s*\d|distance (initiale|minimale|maximale).*toolingshank')
}
function Get-TsmMountApiSignatures {
    # Metadata only: do not invoke reflected methods or load additional assemblies.
    $result=@()
    foreach($assembly in [AppDomain]::CurrentDomain.GetAssemblies()){
        if($assembly.GetName().Name -notmatch '^TopSolid\..*Automating$'){continue}
        try{$types=$assembly.GetExportedTypes()}catch{continue}
        foreach($type in $types){
            if(-not $type.IsInterface -or $type.Name -notmatch 'Tools|Pockets|Mechanisms|Parameters|Assemblies|Elements|Machines|Constraints|Positioning|Joints|Kinematics'){continue}
            foreach($method in $type.GetMethods()){
                if($method.Name -match 'Joint|Driving|Mount|Shank|Stick|Offset|Indexation|Orientation|Inclination|Articulation|Distance|Pocket|Tool|Parameter|SetValue|Constraint|Positioning|GetProperties|GetProperty|GetParent|GetConstituents|GetTypeFullName'){
                    $result+=@([pscustomobject]@{interface=$type.FullName;signature=$method.ToString();assembly=$assembly.GetName().Name})
                }
            }
        }
    }
    return $result
}
function Get-TsmMountDiagnosticSnapshot {
    param($CamRow)
    if($null -eq $CamRow -or -not $CamRow.IdObject -or -not $script:CamConnected){throw 'Select a live CAM document first.'}
    $doc=$script:Documents.GetDocument($CamRow.IdObject)
    if($null -eq $doc -or $doc.IsEmpty -or -not $script:CamDocuments.IsCam($doc)){throw 'Not a CAM document.'}
    $script:Documents.Open([ref]$doc)
    $pdmId=[string]($script:Documents.GetPdmObject($doc)).Id
    if($pdmId -ne [string]$CamRow.PdmId){throw 'Selected CAM identity changed.'}
    $tools=@();$related=@();$kernel=@();$joints=@();$jointSeen=@{};$failures=@();$seen=@{}
    foreach($usedOnly in @($false,$true)){
        try{
            foreach($tool in @($script:CamDocuments.GetTools($doc,[bool]$usedOnly))){
                if($null -eq $tool -or $tool.IsEmpty){continue}
                $key=[string](Get-CamElementCacheKey $tool)
                if($seen.ContainsKey($key)){continue};$seen[$key]=$true
                $rows=@();$err=''
                try{foreach($p in @($script:CamTools.GetParameters($tool))){$rows+=@(Get-TsmMountParameterDiagnostic $p)}}catch{$err=$_.Exception.Message}
                $evidence=Get-TsmPocketOccurrenceEvidence (($rows|ForEach-Object {$_.name+' = '+$_.display}) -join "`n")
                $tools+=@([pscustomobject]@{nativeToolKey=$key;name=(Safe-CamName $tool);evidence=$evidence;ownerTrace=@(Get-TsmPocketOwnerTrace $tool);parameters=$rows;error=$err})
            }
        }catch{$failures+=@('tool enumeration: '+$_.Exception.Message)}
    }
    $pattern='(?i)liaison|glissi[eè]re|pilotage|joint|prismatic|driving|articulation|mount|shank|stick.?out|sortie|indexation|orientation|inclinaison|offset|d[eé]calage'
    try{
        foreach($element in @($script:Elements.GetElements($doc))){
            if($null -eq $element -or $element.IsEmpty){continue}
            $name=Safe-CamName $element
            if($name -notmatch $pattern){continue}
            $related+=@([pscustomobject]@{nativeKey=[string](Get-CamElementCacheKey $element);name=$name;ownerTrace=@(Get-TsmPocketOwnerTrace $element)})
            if(Test-TsmMountJointCandidateName $name){
                $candidates=@($element)
                try{
                    $parent=$script:Elements.GetParent($element)
                    if($null -ne $parent -and -not $parent.IsEmpty){$candidates+=@($parent)}
                }catch{$failures+=@('joint parent: '+$_.Exception.Message)}
                foreach($candidate in $candidates){
                    $jointKey=[string](Get-CamElementCacheKey $candidate)
                    if(-not $jointKey -or $jointSeen.ContainsKey($jointKey)){continue}
                    $jointSeen[$jointKey]=$true
                    try{$joints+=@(Get-TsmJointElementEvidence $candidate)}catch{$failures+=@('joint '+$jointKey+': '+$_.Exception.Message)}
                }
            }
        }
    }catch{$failures+=@('related elements: '+$_.Exception.Message)}
    try{
        foreach($p in @($script:Parameters.GetParameters($doc))){
            if($null -eq $p -or $p.IsEmpty){continue}
            $n=Safe-ElementName $p;$f=Safe-FriendlyName $p
            if(($n+' '+$f) -notmatch $pattern){continue}
            $v=Get-PlainParameterValue $p
            $kernel+=@([pscustomobject]@{nativeKey=[string](Get-CamElementCacheKey $p);value=$v;ownerTrace=@(Get-TsmPocketOwnerTrace $p)})
        }
    }catch{$failures+=@('kernel parameters: '+$_.Exception.Message)}
    return [pscustomobject]@{cam=[string]$CamRow.Name;camPdmId=$pdmId;tools=$tools;relatedElements=$related;jointElementEvidence=$joints;kernelParameters=$kernel;errors=$failures}
}
function New-TsmPocketInventoryDiagnostic {
    param($Source,$Target,[object[]]$Rows)
    if($null -eq $Source -or $null -eq $Target -or -not $Source.camPdmId -or -not $Target.camPdmId -or $Source.camPdmId -eq $Target.camPdmId){throw 'Compare two distinct CAM documents first.'}
    return [ordered]@{
        schema='tsm-pocket-inventory-diagnostic-v1';version=[string]$script:AppVersion
        exportedUtc=[DateTime]::UtcNow.ToString('o');status='READ_ONLY_NOT_APPLIED'
        source=$Source;destination=$Target;comparison=@($Rows)
    }
}
function Get-TsmPocketLiveSetup {
    param($CamRow)
    if($null -eq $CamRow -or -not $CamRow.IdObject){throw 'Choose a real CAM document.'}
    if(-not $script:CamConnected){throw 'CAM automation is not connected.'}
    $machines=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Machines
    $pocketsApi=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Pockets
    if($null -eq $machines -or $null -eq $pocketsApi){throw 'Installed TopSolid does not expose machine pockets.'}
    $doc=$script:Documents.GetDocument($CamRow.IdObject)
    if($null -eq $doc -or $doc.IsEmpty -or -not $script:CamDocuments.IsCam($doc)){throw 'The chosen document is not a CAM.'}
    # TopSolid must make the CAM active for its machine pocket APIs.
    try{$script:Documents.Open([ref]$doc)}catch{Write-Log ('Pocket readback: could not open CAM '+$_.Exception.Message) 'WARN'}
    $machineId=$script:CamDocuments.GetMachine($doc)
    if($null -eq $machineId -or $machineId.IsEmpty){throw 'CAM has no machine. Cannot inspect pockets.'}
    $machineName=Safe-CamName $machineId
    if (-not $machineName -or $machineName -in @('<empty>','<unnamed>','<name-error>')) { throw 'Machine name unavailable; cannot establish a safe setup identity.' }
    $carrierRows=New-Object System.Collections.ArrayList
    # Prefer the actual turret/toolholder owner of each pocket before the
    # machine-wide fallback, so the UI can identify turret pockets correctly.
    foreach($carrierKind in @('toolholder','magazine')) {
        try {
            $items=if($carrierKind -eq 'magazine'){@($machines.GetMagazines($machineId))}else{@($machines.GetToolHolders($machineId))}
            foreach($element in @($items)){
                if($null -eq $element -or $element.IsEmpty){continue}
                [void]$carrierRows.Add([pscustomobject]@{Id=$element;Name=(Safe-CamName $element);Kind=$carrierKind})
            }
        } catch { Write-Log ('Pocket carrier read failed: '+$carrierKind+' '+$_.Exception.Message) 'WARN' }
    }
    [void]$carrierRows.Add([pscustomobject]@{Id=$machineId;Name='Machine';Kind='machine'})
    $seenElement=@{}
    $nameIndex=@{}
    $found=New-Object System.Collections.ArrayList
    # Some TopSolid builds omit magazine pockets from GetPockets. Read the
    # CAM element owner as a fallback for known carriers and named virtual magazines.
    $pocketsByOwner=@{};$knownCarriers=@{};$virtualReadIncomplete=$false;$virtualToolReadFailed=$false
    foreach($carrier in @($carrierRows.ToArray())) {
        $k=[string](Get-CamElementCacheKey $carrier.Id)
        if($k -and -not $knownCarriers.ContainsKey($k)){$knownCarriers[$k]=$carrier}
    }
    try {
        foreach($element in @($script:Elements.GetElements($doc))) {
            if($null -eq $element -or $element.IsEmpty -or -not $pocketsApi.IsPocket($element)){continue}
            $owner=$script:Elements.GetOwner($element)
            if($null -eq $owner -or $owner.IsEmpty){continue}
            $ownerKey=[string](Get-CamElementCacheKey $owner)
            if(-not $ownerKey){continue}
            if(-not $knownCarriers.ContainsKey($ownerKey)){
                $ownerName=Safe-CamName $owner
                $kind='';$carrierLabel=$ownerName
                if(Test-TsmPocketVirtual ([pscustomobject]@{carrier=$ownerName})){$kind='virtual'}
                else {
                    # A dual-holder may have native child pockets owned by a nested
                    # machine element. Accept only an actual owner chain to a known carrier.
                    $ancestor=$owner;$visited=@{};$labels=@($ownerName)
                    for($depth=0;$depth -lt 12;$depth++){
                        $ancestor=$script:Elements.GetOwner($ancestor)
                        if($null -eq $ancestor -or $ancestor.IsEmpty){break}
                        $ak=[string](Get-CamElementCacheKey $ancestor)
                        if(-not $ak -or $visited.ContainsKey($ak)){break};$visited[$ak]=$true
                        if($knownCarriers.ContainsKey($ak)){
                            $parent=$knownCarriers[$ak]
                            if($parent.Kind -in @('toolholder','magazine','virtual')){$kind=$parent.Kind;$carrierLabel=($parent.Name+' / '+($labels -join ' / '))}
                            break
                        }
                        $labels=@((Safe-CamName $ancestor))+@($labels)
                    }
                }
                if(-not $kind){continue}
                $nativeCarrier=[pscustomobject]@{Id=$owner;Name=$carrierLabel;Kind=$kind}
                $carrierRows.Insert(0,$nativeCarrier);$knownCarriers[$ownerKey]=$nativeCarrier
            }
            if(-not $pocketsByOwner.ContainsKey($ownerKey)){$pocketsByOwner[$ownerKey]=@()}
            $pocketsByOwner[$ownerKey]=@($pocketsByOwner[$ownerKey])+@($element)
        }
    }catch{$virtualReadIncomplete=$true;Write-Log ('Pocket owner scan unavailable: '+$_.Exception.Message) 'WARN'}
    $orderedCarriers=@($carrierRows.ToArray() | Where-Object {Test-TsmPocketVirtual ([pscustomobject]@{carrier=$_.Name;carrierKind=$_.Kind})})+@($carrierRows.ToArray() | Where-Object {-not (Test-TsmPocketVirtual ([pscustomobject]@{carrier=$_.Name;carrierKind=$_.Kind}))})
    foreach($carrier in $orderedCarriers) {
        $nativePockets=@()
        try {$nativePockets=@($machines.GetPockets($carrier.Id))}
        catch{Write-Log ('GetPockets failed: '+$carrier.Name+' '+$_.Exception.Message) 'WARN'}
        $ownerKey=[string](Get-CamElementCacheKey $carrier.Id)
        if($ownerKey -and $pocketsByOwner.ContainsKey($ownerKey)){$nativePockets=@($nativePockets)+@($pocketsByOwner[$ownerKey])}
        foreach($pocket in @($nativePockets)) {
            if($null -eq $pocket -or $pocket.IsEmpty){continue}
            $nativeKey=Get-CamElementCacheKey $pocket
            if(-not $nativeKey){throw 'A machine pocket lacks a native identity.'}
            $pocketName=Safe-CamName $pocket
            # If a narrower known owner exists, defer to that native carrier.
            $actualOwner=$script:Elements.GetOwner($pocket)
            if($null -ne $actualOwner -and -not $actualOwner.IsEmpty){
                $actualOwnerKey=[string](Get-CamElementCacheKey $actualOwner)
                if($actualOwnerKey -ne $ownerKey -and $knownCarriers.ContainsKey($actualOwnerKey)){continue}
            }
            if($seenElement.ContainsKey($nativeKey)){continue}
            $virtual=Test-TsmPocketVirtual ([pscustomobject]@{carrier=$carrier.Name;carrierKind=$carrier.Kind;pocket=$pocketName})
            $kind=if($virtual){'virtual'}else{[string]$carrier.Kind}
            $seenElement[$nativeKey]=$true
            $tools=@()
            try{$tools=@($pocketsApi.GetTool($pocket) | Where-Object { $null -ne $_ -and -not $_.IsEmpty })}
            catch{
                if(-not $virtual){throw ('Failed to read pocket '+$pocketName+': '+$_.Exception.Message)}
                $virtualReadIncomplete=$true;$virtualToolReadFailed=$true;Write-Log ('Virtual pocket read failed: '+$pocketName+' '+$_.Exception.Message) 'WARN';continue
            }
            $toolRecords=New-Object System.Collections.ArrayList
            foreach($tool in $tools){
                # A pocket may contain more than one physical cutting tool.
                # Each item retains its own native and verified PDM identity.
                $pdmId='';$toolName=Safe-CamName $tool
                try {
                    $pdm=Resolve-CamPdmObjectId ($script:CamTools.GetPdmId($tool))
                    if($null -ne $pdm -and (Test-IsPdmObjectId $pdm)){
                        $pdmId=[string]$pdm.Id
                        $toolName=Safe-PdmName $pdm
                    }
                } catch { Write-Log ('Pocket tool PDM identity unavailable: '+$_.Exception.Message) 'WARN' }
                $e=$null
                try{$e=Get-TsmPocketLiveEvidence $tool $pdmId}catch{Write-Log ('Pocket native evidence unavailable: '+$_.Exception.Message) 'WARN'}
                if($null -ne $e){$pdmId=[string]$e.toolPdmId}
                [void]$toolRecords.Add([pscustomobject]@{
                    toolPdmId=$pdmId;toolName=[string]$toolName
                    nativeToolKey=[string](Get-CamElementCacheKey $tool)
                    logicalPosition=[string]$e.logicalPosition;logicalCarrier=[string]$e.logicalCarrier
                    precisePdmId=[string]$e.precisePdmId;stickoutMm=$e.stickoutMm;indexationDeg=$e.indexationDeg;orientationDeg=$e.orientationDeg;inclinationDeg=$e.inclinationDeg;identityOrigin=[string]$e.identityOrigin
                })
            }
            $toolList=@($toolRecords.ToArray())
            $singlePdm=if($toolList.Count -eq 1){[string]$toolList[0].toolPdmId}else{''}
            $slot=[pscustomobject]@{
                carrier=[string]$carrier.Name;carrierKind=$kind
                pocket=[string]$pocketName;nativePocketKey=[string]$nativeKey;nativeCarrierKey=[string]$ownerKey
                pocketAmbiguous=$false;toolCount=$toolList.Count
                toolPdmId=$singlePdm;toolName=(Format-TsmPocketToolSummary $toolList $toolList.Count)
                toolNumber='';tools=$toolList
            }
            if(-not (Get-TsmPocketSlotKey $slot)){throw 'Unnamed pocket; cannot compare safely.'}
            $labelKey=Get-TsmPocketSlotKey $slot
            if($nameIndex.ContainsKey($labelKey)) {
                # Several native sub-pockets have the same visible name.
                # Show each separately but refuse an inferred cross-CAM match.
                $oldIndex=[int]$nameIndex[$labelKey]
                $old=$found[$oldIndex]
                if(-not $old.pocketAmbiguous){
                    $old.pocketAmbiguous=$true
                    $old.pocket=([string]$old.pocket+' [native '+[string]$old.nativePocketKey+']')
                }
                $slot.pocketAmbiguous=$true
                $slot.pocket=([string]$slot.pocket+' [native '+$nativeKey+']')
            }else{$nameIndex[$labelKey]=$found.Count}
            [void]$found.Add($slot)
        }
    }
    if($found.Count -eq 0){throw 'TopSolid returned no machine pockets; no setup copied.'}
    Assert-TsmPocketReadCapacity @($found.ToArray()) ([string]$CamRow.Name)
    # The machine pocket API is not a complete guarantee of CAM coverage.
    # Cross-check the selected document's mounted AND used tool inventories.
    # This is particularly important for T1-P1 / T1-P2, where both physical
    # cutting positions can use the same PDM document but separate ElementIds.
    $camInventory=New-Object System.Collections.ArrayList
    $seenCamTools=@{}
    $inventoryFailures=New-Object System.Collections.ArrayList
    foreach($usedOnly in @($false,$true)) {
        $mode=if($usedOnly){'used'}else{'mounted'}
        Set-UiBusyMessage ('Checking '+$mode+' CAM tool instances: '+[string]$CamRow.Name)
        try {
            foreach($tool in @($script:CamDocuments.GetTools($doc,[bool]$usedOnly))) {
                if($null -eq $tool -or $tool.IsEmpty){continue}
                $key=[string](Get-CamElementCacheKey $tool)
                if(-not $key){continue}
                if($seenCamTools.ContainsKey($key)){continue}
                $seenCamTools[$key]=$true
                $name=Safe-CamName $tool;$pdmId='';$number=''
                try {
                    $pdm=Resolve-CamPdmObjectId ($script:CamTools.GetPdmId($tool))
                    if($null -ne $pdm -and (Test-IsPdmObjectId $pdm)) {
                        $pdmId=[string]$pdm.Id
                        $name=Safe-PdmName $pdm
                    }
                }catch{Write-Log ('CAM tool identity unavailable: '+$_.Exception.Message) 'WARN'}
                $e=$null
                try{$e=Get-TsmPocketLiveEvidence $tool $pdmId}catch{Write-Log ('Native CAM evidence unavailable: '+$_.Exception.Message) 'WARN'}
                if($null -ne $e){$pdmId=[string]$e.toolPdmId;$number=([regex]::Match([string]$e.logicalPosition,'^T([0-9]+)').Groups[1].Value)}
                [void]$camInventory.Add([pscustomobject]@{
                    nativeToolKey=$key;toolPdmId=$pdmId;toolName=$name;toolNumber=$number;ownerTrace=@(Get-TsmPocketOwnerTrace $tool)
                    logicalPosition=[string]$e.logicalPosition;logicalCarrier=[string]$e.logicalCarrier
                    precisePdmId=[string]$e.precisePdmId;stickoutMm=$e.stickoutMm;indexationDeg=$e.indexationDeg;orientationDeg=$e.orientationDeg;inclinationDeg=$e.inclinationDeg;identityOrigin=[string]$e.identityOrigin
                })
            }
        }catch{
            [void]$inventoryFailures.Add($mode)
            Write-Log ('CAM '+$mode+' tool inventory read failed: '+$_.Exception.Message) 'WARN'
        }
    }
    $inventoryIndex=@{}
    foreach($record in @($camInventory.ToArray())){$inventoryIndex[[string]$record.nativeToolKey]=$record}
    foreach($slot in @($found.ToArray())) {
        foreach($item in @($slot.tools)) {
            $record=$inventoryIndex[[string]$item.nativeToolKey]
            if($null -eq $record){continue}
            # Same document, same native element only. Never copy identity from a name or T number.
            if(-not $item.logicalPosition -and $record.logicalPosition){$item.logicalPosition=[string]$record.logicalPosition;$item.logicalCarrier=[string]$record.logicalCarrier}
            if(-not $item.precisePdmId){$item.precisePdmId=[string]$record.precisePdmId}
            if($null -eq $item.stickoutMm){$item.stickoutMm=$record.stickoutMm}
            foreach($field in @('indexationDeg','orientationDeg','inclinationDeg')){
                if($null -eq $item.$field){$item.$field=$record.$field}
                elseif($null -ne $record.$field -and -not (Test-TsmMountAngleMatches $item.$field $record.$field)){$item.$field=$null}
            }
            if(($item.toolPdmId -and $record.toolPdmId -and $item.toolPdmId -ne $record.toolPdmId) -or $item.identityOrigin -eq 'Conflicting native identity' -or $record.identityOrigin -eq 'Conflicting native identity'){$item.toolPdmId='';$item.identityOrigin='Conflicting native identity'}
            elseif(-not $item.toolPdmId -and $record.toolPdmId){$item.toolPdmId=[string]$record.toolPdmId;$item.toolName=[string]$record.toolName;$item.identityOrigin=[string]$record.identityOrigin}
        }
        if([int]$slot.toolCount -eq 1){$slot.toolPdmId=[string]$slot.tools[0].toolPdmId;$slot.toolName=[string]$slot.tools[0].toolName}
    }
    $setup=[pscustomobject]@{
        schema='tsm-tool-pocket-setup-v1';version=[string]$script:AppVersion;capturedUtc=[DateTime]::UtcNow.ToString('o')
        machine=[string]$machineName;cam=[string]$CamRow.Name;camPdmId=[string]$CamRow.PdmId
        project=([string]$CamRow.Path).Split([char]92)[0];pockets=@($found.ToArray())
        unlocatedTools=@();inventoryCoverage=if($inventoryFailures.Count -eq 0 -and -not $virtualToolReadFailed){'Complete'}else{'Partial'}
        mountedAndUsedCount=$camInventory.Count;camInventory=@($camInventory.ToArray());inventoryReadFailures=@($inventoryFailures.ToArray());virtualInventoryStatus=if($virtualReadIncomplete){'Partial'}else{'Enumerated'}
    }
    $setup.unlocatedTools=@(Get-TsmPocketUnlocatedTools -Setup $setup -CamTools @($camInventory.ToArray()))
    if(@($setup.unlocatedTools).Count -gt 0) {
        Write-Log ('CAM '+[string]$CamRow.Name+': '+@($setup.unlocatedTools).Count+' tool instance(s) have NO verified pocket. Not eligible for automatic sync.') 'WARN'
    }
    return $setup
}

function Save-TsmPocketSetup {
    param($Setup)
    if($null -eq $Setup -or $Setup.schema -ne 'tsm-tool-pocket-setup-v1'){throw 'Invalid setup data.'}
    $folder=$script:TsmPocketSetupFolder
    if(-not (Test-Path -LiteralPath $folder -PathType Container)){[void][IO.Directory]::CreateDirectory($folder)}
    $dialog=New-Object System.Windows.Forms.SaveFileDialog
    $dialog.Title='Save machine pocket setup';$dialog.Filter='TopSolid pocket setup (*.json)|*.json'
    $dialog.InitialDirectory=$folder;$dialog.DefaultExt='json';$dialog.AddExtension=$true;$dialog.OverwritePrompt=$true
    $base=[regex]::Replace(([string]$Setup.machine+'-'+[string]$Setup.cam),'[^a-zA-Z0-9_-]+','_')
    $dialog.FileName=($base+'-'+(Get-Date -Format 'yyyyMMdd-HHmm')+'.json')
    if($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){return ''}
    $json=ConvertTo-Json -InputObject $Setup -Depth 8
    [IO.File]::WriteAllText($dialog.FileName,$json,[Text.Encoding]::UTF8)
    return [string]$dialog.FileName
}

function Read-TsmPocketSetup {
    param([string]$Path)
    if(-not (Test-Path -LiteralPath $Path -PathType Leaf)){throw 'Saved setup file not found.'}
    $data=([IO.File]::ReadAllText($Path,[Text.Encoding]::UTF8) | ConvertFrom-Json)
    if($null -eq $data -or [string]$data.schema -ne 'tsm-tool-pocket-setup-v1'){throw 'Not a compatible Tool Setup snapshot.'}
    if(-not $data.machine){throw 'Snapshot has invalid machine data.'}
    Assert-TsmPocketReadCapacity @($data.pockets) 'Saved setup'
    return $data
}

# Independent PDM browsing for Tool Setup. Never mutate the CAM tab's
# CamRows, project combo, inspected CAM or document grid while looking up
# a source or destination in another project.
# UI-only substring matching. Search the project inventory already in memory,
# or the selected project's cached CAM list. Never enumerate PDM on TextChanged.
function Get-TsmPocketSearchChoices {
    param([object[]]$Items,[string]$Query)
    if ([string]::IsNullOrWhiteSpace($Query)) { return @($Items) }
    $needle=$Query.Trim()
    $filtered=New-Object System.Collections.ArrayList
    foreach($item in @($Items)) {
        if($null -eq $item){continue}
        $text=([string]$item.Name+' '+[string]$item.Path)
        if($text.IndexOf($needle,[StringComparison]::OrdinalIgnoreCase) -ge 0) {
            [void]$filtered.Add($item)
        }
    }
    return @($filtered.ToArray())
}

function Get-TsmPocketProjectChoices {
    if (-not $script:CamConnected) { throw 'Connect TopSolid CAM first.' }
    $projects=@($script:Pdm.GetProjects($true,$false))
    $choices=New-Object System.Collections.ArrayList
    foreach($p in @($projects | Sort-Object { Safe-PdmName $_ })) {
        if ($null -eq $p -or $p.IsEmpty) { continue }
        [void]$choices.Add([pscustomobject]@{Name=(Safe-PdmName $p);IdObject=$p;ProjectKey=(Get-CamProjectKey $p)})
    }
    return @($choices.ToArray())
}

function Get-TsmPocketProjectCams {
    param($Project,[hashtable]$Cache)
    if ($null -eq $Project -or $null -eq $Project.IdObject -or $Project.IdObject.IsEmpty) { throw 'Select a valid PDM project.' }
    $projectKey=Get-CamProjectKey $Project.IdObject
    if (-not $projectKey) { throw 'Project has no verifiable identity.' }
    if ($null -ne $Cache -and $Cache.ContainsKey($projectKey)) { return @($Cache[$projectKey]) }
    $all=New-Object System.Collections.ArrayList
    $seen=@{}
    Add-RecursiveDocuments 'Project' $Project.IdObject ([string]$Project.Name) $all $seen
    $candidates=@($all | Where-Object {
        ([string]$_.Extension -match '(?i)^\.Top(?:Mill|Turn|Cam|MillTurn|MillTurnProcess)') -or
        ([string]$_.Name -match '(?i)(?:millturn|machining|usinage|process)')
    })
    if ($candidates.Count -eq 0) { $candidates=@($all) }
    $found=New-Object System.Collections.ArrayList
    $n=0
    foreach($candidate in $candidates){
        $n++
        if (($n % 10) -eq 1) {
            Set-UiBusyMessage ('Checking project CAM {0}/{1}: {2}' -f $n,$candidates.Count,[string]$candidate.Name)
            [Windows.Forms.Application]::DoEvents()
        }
        if (Test-CamRow $candidate) {
            $candidate.IsCam=$true
            $candidate.Role='CAM'
            [void]$found.Add($candidate)
        }
    }
    $result=@($found.ToArray() | Sort-Object Path,Name)
    if ($null -ne $Cache) { $Cache[$projectKey]=$result }
    return @($result)
}

function Find-TsmPocketProjectChoice {
    param([object[]]$Choices,$CamRow)
    if ($null -eq $CamRow -or $null -eq $CamRow.IdObject) { return $null }
    $project=$null
    try { $project=$script:Pdm.GetProject($CamRow.IdObject) }
    catch { Write-Log ('Could not locate CAM project: '+$_.Exception.Message) 'WARN';return $null }
    $key=Get-CamProjectKey $project
    if (-not $key) { return $null }
    foreach($choice in @($Choices)) {
        if ([string]::Equals([string]$choice.ProjectKey,[string]$key,[StringComparison]::OrdinalIgnoreCase)) { return $choice }
    }
    return $null
}

function Find-TsmPocketCamIndex {
    param($CamCombo,$CamRow)
    if ($null -eq $CamCombo -or $null -eq $CamRow) { return -1 }
    for($ix=0;$ix -lt $CamCombo.Items.Count;$ix++) {
        if(Test-SameCamRow $CamCombo.Items[$ix] $CamRow){return $ix}
    }
    return -1
}

# A saved tool setup remains an audit artifact in this TEST build. Direct writes
# Actual Add is isolated in Invoke-TsmVerifiedSingleAdd; move/replace/adjust stay draft-only.

# Experimental UI handoff only. The public command is invoked with a verified
# selection; all mounting edits and acceptance are performed by the operator.
function Get-TsmEditorCandidate {
    param($Target,$Row)
    if($null -eq $Target -or $null -eq $Row -or $Row.IsVirtual -or $Row.TargetCount -ne 1 -or -not $Row.TargetNativeToolKey){throw 'Select one identified, non-virtual destination tool.'}
    if($Target.inventoryCoverage -ne 'Complete'){throw 'Destination inventory is incomplete. Compare again.'}
    $records=@($Target.camInventory|Where-Object {$_.nativeToolKey -eq $Row.TargetNativeToolKey})
    if($records.Count -ne 1){throw 'Destination occurrence is not unique. Compare again.'}
    $t=$records[0]
    if(-not $t.toolPdmId -or -not $t.precisePdmId -or $t.toolPdmId -ne $Row.TargetPdmId){throw 'Exact destination identity is missing.'}
    if($t.logicalPosition -and $t.logicalCarrier){return $t}
    if($t.logicalPosition -or $t.logicalCarrier){throw 'Partial native logical position; review manually.'}
    $slots=@($Target.pockets|Where-Object {(Get-TsmPocketSlotKey $_) -eq $Row.Slot})
    if($slots.Count -ne 1){throw 'Exact destination physical pocket is missing.'}
    $p=$slots[0];$tools=@(Get-TsmPocketToolEntries $p)
    if((Test-TsmPocketVirtual $p) -or $p.pocketAmbiguous -or $p.carrierKind -notin @('magazine','toolholder') -or -not $p.nativePocketKey -or -not $p.nativeCarrierKey -or $p.toolCount -ne 1 -or $tools.Count -ne 1 -or $tools[0].nativeToolKey -ne $t.nativeToolKey -or $tools[0].toolPdmId -ne $t.toolPdmId -or $tools[0].precisePdmId -ne $t.precisePdmId){throw 'Exact destination physical pocket or occurrence is not verified.'}
    $copy=$t.PSObject.Copy()
    $copy|Add-Member -NotePropertyName PhysicalPocket -NotePropertyValue $p -Force
    return $copy
}
function Get-TsmEditorLiveDocument {
    param($CamRow,$ExpectedCam)
    if($null -eq $CamRow -or -not $CamRow.IdObject -or $CamRow.PdmId -ne $ExpectedCam){throw 'Destination CAM selection changed. Compare again.'}
    $doc=$script:Documents.GetDocument($CamRow.IdObject)
    $active=$script:Documents.EditedDocument
    if($null -eq $doc -or $doc.IsEmpty -or $null -eq $active -or $active.IsEmpty -or -not $active.Equals($doc) -or -not $script:CamDocuments.IsCam($active) -or [string]($script:Documents.GetPdmObject($active)).Id -ne $ExpectedCam){throw 'Activate the exact destination CAM tab in TopSolid, not the master or library document.'}
    return $active
}
# Only an exact native occurrence in the selected creation operation's constituent graph is proof.
function Test-TsmEditorCreationContainsTool {
    param($Operation,$Tool,$Doc)
    if($null -eq $Operation -or $Operation.IsEmpty -or -not $Operation.DocumentId.Equals($Doc)){return $false}
    if([string]$script:Elements.GetTypeFullName($Operation) -cne 'TopSolid.Cam.NC.Kernel.DB.Tools.Operations.NCToolEntityCreation'){return $false}
    $pending=New-Object System.Collections.Queue
    $pending.Enqueue($Operation);$seen=@{}
    while($pending.Count -gt 0 -and $seen.Count -lt 256){
        $current=$pending.Dequeue()
        if($null -eq $current -or $current.IsEmpty -or -not $current.DocumentId.Equals($Doc)){continue}
        $key=[string](Get-CamElementCacheKey $current)
        if(-not $key -or $seen.ContainsKey($key)){continue};$seen[$key]=$true
        if($current.Equals($Tool)){return $true}
        try{
            foreach($child in @($script:Elements.GetConstituents($current))){
                if($null -ne $child -and -not $child.IsEmpty){$pending.Enqueue($child)}
            }
        }catch{Write-Log ('Editor constituent lookup unavailable for '+$key+': '+$_.Exception.Message) 'DEBUG'}
    }
    return $false
}
function Get-TsmEditorCreationOperation {
    param($Tool,$Doc,$SelectedOperation)
    $pending=New-Object System.Collections.Queue
    $pending.Enqueue($Tool);$seen=@{};$creation=@();$lookupFailed=$false
    while($pending.Count -gt 0 -and $seen.Count -lt 40){
        $current=$pending.Dequeue()
        if($null -eq $current -or $current.IsEmpty -or -not $current.DocumentId.Equals($Doc)){continue}
        $key=Get-CamElementCacheKey $current
        if(-not $key -or $seen.ContainsKey($key)){continue};$seen[$key]=$true
        if([string]$script:Elements.GetTypeFullName($current) -ceq 'TopSolid.Cam.NC.Kernel.DB.Tools.Operations.NCToolEntityCreation'){$creation+=@($current);continue}
        foreach($relation in @('Parent','Owner')){
            try{
                $ancestor=if($relation -eq 'Parent'){$script:Elements.GetParent($current)}else{$script:Elements.GetOwner($current)}
                if($null -ne $ancestor -and -not $ancestor.IsEmpty){$pending.Enqueue($ancestor)}
            }catch{$lookupFailed=$true;Write-Log ('Editor '+$relation+' lookup unavailable for '+$key+': '+$_.Exception.Message) 'DEBUG'}
        }
    }
    if($creation.Count -eq 1 -and $pending.Count -eq 0 -and -not $lookupFailed){return $creation[0]}
    if($creation.Count -eq 0 -and $pending.Count -eq 0 -and (Test-TsmEditorCreationContainsTool $SelectedOperation $Tool $Doc)){return $SelectedOperation}
    Write-Log ('Editor ownership unresolved: tool '+(Get-CamElementCacheKey $Tool)+'; selected operation '+(Get-CamElementCacheKey $SelectedOperation)+'; ancestors '+($seen.Keys -join ',')+'; creation matches '+$creation.Count) 'WARN'
    throw 'Cannot prove which native tool creation operation owns this occurrence. No command invoked. In the destination CAM, select its Creation d''outil operation (not the library tool) and retry; or open the mounted tool editor manually and click Export editor controls.'
}
function Test-TsmEditorSelection {
    param($SelectedOperation,$SelectedEntity,$ExpectedOperation,$ExpectedTool)
    $hasOp=($null -ne $SelectedOperation -and -not $SelectedOperation.IsEmpty)
    $hasEntity=($null -ne $SelectedEntity -and -not $SelectedEntity.IsEmpty)
    if($hasOp -and -not $SelectedOperation.Equals($ExpectedOperation)){return $false}
    if($hasEntity -and -not $SelectedEntity.Equals($ExpectedTool)){return $false}
    return ($hasOp -or $hasEntity)
}
function Get-TsmEditorLiveOccurrence {
    param($Doc,$Expected,[bool]$RequireOldKey)
    $matches=@()
    if($Expected.PSObject.Properties['PhysicalPocket']){
        $api=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Pockets
        $p=Get-TsmAddPocket $Doc $Expected.PhysicalPocket $api
        $mounted=@($api.GetTool($p)|Where-Object {$null -ne $_ -and -not $_.IsEmpty})
        if($mounted.Count -ne 1 -or -not $mounted[0].DocumentId.Equals($Doc)){throw 'Physical destination pocket does not contain exactly one local tool.'}
        $e=Get-TsmPocketLiveEvidence $mounted[0]
        if($RequireOldKey -and (Get-CamElementCacheKey $mounted[0]) -ne $Expected.nativeToolKey){throw 'Destination occurrence key changed. Compare again.'}
        if($e.toolPdmId -ne $Expected.toolPdmId -or $e.precisePdmId -ne $Expected.precisePdmId){throw 'Destination tool or revision changed.'}
        return [pscustomobject]@{Tool=$mounted[0];Evidence=$e}
    }
    foreach($tool in @($script:CamDocuments.GetTools($Doc,$false))){
        if($null -eq $tool -or $tool.IsEmpty){continue}
        if(-not $tool.DocumentId.Equals($Doc)){throw 'Mounted tool enumeration returned a foreign document.'}
        $e=Get-TsmPocketLiveEvidence $tool
        if($e.logicalPosition -eq $Expected.logicalPosition -and $e.logicalCarrier -eq $Expected.logicalCarrier){$matches+=@([pscustomobject]@{Tool=$tool;Evidence=$e})}
    }
    if($matches.Count -ne 1){throw 'Cannot uniquely resolve the destination mounted occurrence.'}
    if($RequireOldKey -and (Get-CamElementCacheKey $matches[0].Tool) -ne $Expected.nativeToolKey){throw 'Destination occurrence key changed. Compare again.'}
    $e=$matches[0].Evidence
    if($e.toolPdmId -ne $Expected.toolPdmId -or $e.precisePdmId -ne $Expected.precisePdmId){throw 'Destination tool or revision changed.'}
    return $matches[0]
}
function Get-TsmEditorPreflight {
    param($CamRow,$Target,$Row)
    if([string]$script:Application.ActiveCommandFullName){throw 'Finish or cancel the active TopSolid command first.'}
    $expected=Get-TsmEditorCandidate $Target $Row
    $doc=Get-TsmEditorLiveDocument $CamRow $Target.camPdmId
    $live=Get-TsmEditorLiveOccurrence $doc $expected $true
    $operation=Get-TsmEditorCreationOperation $live.Tool $doc $script:User.SelectedOperation
    if(-not (Test-TsmEditorSelection $script:User.SelectedOperation $script:User.SelectedEntity $operation $live.Tool)){
        throw ('Select the exact tool or creation operation in TopSolid first: '+(Safe-CamName $operation)+' [native '+(Get-CamElementCacheKey $operation)+'] / '+$expected.logicalPosition+'. Then retry the button without opening the editor manually.')
    }
    return [pscustomobject]@{CamPdmId=$Target.camPdmId;CamName=$Target.cam;Expected=$expected;Before=$live.Evidence;Tool=$live.Tool;Operation=$operation;ProcessId=[int]$script:Application.ProcessId;Desired=[pscustomobject]@{stickoutMm=$Row.SourceStickoutMm;indexationDeg=$Row.SourceIndexationDeg;orientationDeg=$Row.SourceOrientationDeg;inclinationDeg=$Row.SourceInclinationDeg}}
}
function Get-TsmEditorUiEvidence {
    param([int]$ProcessId)
    Add-Type -AssemblyName UIAutomationClient -ErrorAction Stop
    Add-Type -AssemblyName UIAutomationTypes -ErrorAction Stop
    $ids=@('smartRealEditDistance','comboBoxChuckDistance','comboBoxSourceFrames','smartRealEditIndexation','smartRealEditOrientation','smartRealEditXOffset','smartRealEditYOffset','smartRealEditZOffset','comboBoxPockets')
    $root=[System.Windows.Automation.AutomationElement]::RootElement
    $processCondition=[System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty,$ProcessId)
    $windows=$root.FindAll([System.Windows.Automation.TreeScope]::Children,$processCondition)
    $walker=[System.Windows.Automation.TreeWalker]::RawViewWalker
    $dialogs=@();$errors=@();$windowNames=@();$controls=@();$records=@();$truncated=$false
    # Search for an explicit editor title, including embedded Windows Forms dialogs.
    $titles=@('Composants','Components','Component(s)')
    $titleConditions=@($titles|ForEach-Object {[System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::NameProperty,$_)})
    $titleCondition=[System.Windows.Automation.OrCondition]::new([System.Windows.Automation.Condition[]]$titleConditions)
    foreach($win in $windows){
        try{
            $windowNames+=@([pscustomobject]@{name=$win.Current.Name;className=$win.Current.ClassName;handle=$win.Current.NativeWindowHandle})
            $candidates=@()
            if($titles -contains $win.Current.Name){$candidates+=@($win)}
            foreach($el in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants,$titleCondition)){$candidates+=@($el)}
            foreach($el in $candidates){
                $c=$el.Current
                if($c.ProcessId -ne $ProcessId -or $c.IsOffscreen){continue}
                if($c.ControlType -notin @([System.Windows.Automation.ControlType]::Window,[System.Windows.Automation.ControlType]::Pane,[System.Windows.Automation.ControlType]::Custom)){continue}
                $dialogs+=@($el)
            }
        }catch{$errors+=@($_.Exception.Message)}
    }
    $dialogNames=@($dialogs|ForEach-Object {[pscustomobject]@{name=$_.Current.Name;className=$_.Current.ClassName;handle=$_.Current.NativeWindowHandle}})
    $binding='Editor title not uniquely resolved; no field values captured.'
    if($dialogs.Count -eq 1){
        $binding='Unique visible editor title; document/tool identity still requires independent confirmation.'
        $pending=New-Object 'System.Collections.Generic.Queue[object]'
        $pending.Enqueue([pscustomobject]@{Element=$dialogs[0];Parent=-1;Depth=0})
        while($pending.Count -gt 0){
            if($records.Count -ge 1200){$truncated=$true;break}
            $node=$pending.Dequeue();$el=$node.Element
            try{
                $c=$el.Current
                if($c.ProcessId -ne $ProcessId){continue}
                $index=$records.Count;$rect=$c.BoundingRectangle
                $record=[ordered]@{index=$index;parent=$node.Parent;depth=$node.Depth;automationId=$c.AutomationId;name=$c.Name;className=$c.ClassName;controlType=$c.ControlType.ProgrammaticName;handle=$c.NativeWindowHandle;enabled=$c.IsEnabled;offscreen=$c.IsOffscreen;bounds=@($rect.X,$rect.Y,$rect.Width,$rect.Height);labeledBy='';value=$null;valueReadOnly=$null;range=$null;selected=@();patterns=@();errors=@()}
                try{
                    if($null -ne $c.LabeledBy){$record.labeledBy=$c.LabeledBy.Current.Name}
                    $record.patterns=@($el.GetSupportedPatterns()|ForEach-Object {$_.ProgrammaticName})
                    if(-not $c.IsOffscreen){
                        $pat=$null
                        if($el.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern,[ref]$pat)){$record.value=$pat.Current.Value;$record.valueReadOnly=$pat.Current.IsReadOnly}
                        $pat=$null
                        if($el.TryGetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern,[ref]$pat)){$record.range=[pscustomobject]@{value=$pat.Current.Value;min=$pat.Current.Minimum;max=$pat.Current.Maximum;readOnly=$pat.Current.IsReadOnly}}
                        $pat=$null
                        if($el.TryGetCurrentPattern([System.Windows.Automation.SelectionPattern]::Pattern,[ref]$pat)){$record.selected=@($pat.Current.GetSelection()|ForEach-Object {$_.Current.Name})}
                    }
                }catch{$record.errors+=@($_.Exception.Message)}
                $records+=@([pscustomobject]$record)
                if($ids -contains $c.AutomationId -or $ids -contains $c.Name){$controls+=@([pscustomobject]$record)}
                $child=$walker.GetFirstChild($el);$siblings=0
                while($null -ne $child){
                    if($siblings -ge 1200 -or ($pending.Count+$records.Count) -ge 1200){$truncated=$true;break}
                    $pending.Enqueue([pscustomobject]@{Element=$child;Parent=$index;Depth=($node.Depth+1)})
                    $siblings++;$child=$walker.GetNextSibling($child)
                }
            }catch{$errors+=@($_.Exception.Message)}
        }
    }
    $fallback=@($records|Where-Object {-not $_.offscreen -and $_.controlType -in @('ControlType.Edit','ControlType.ComboBox','ControlType.Slider','ControlType.Text','ControlType.TabItem')})
    return [pscustomobject]@{windowCount=$windows.Count;windowNames=$windowNames;dialogCount=$dialogs.Count;dialogNames=$dialogNames;dialogBinding=$binding;truncated=$truncated;expectedIds=$ids;controls=$controls;visibleCandidates=$fallback;rawTree=$records;errors=$errors}
}

# The native Tool Manager owns copy/paste and its undo sequence. Do not send
# synthetic keystrokes or guess clipboard contents, tool selections or prompts.
function Open-TsmNativeToolManager {
    param($CamRow)
    if($null -eq $CamRow -or -not $CamRow.IdObject -or -not [string]$CamRow.PdmId){throw 'Select a live CAM first.'}
    if([string]$script:Application.ActiveCommandFullName){throw 'Finish or cancel the current TopSolid command first.'}
    $doc=$script:Documents.GetDocument($CamRow.IdObject)
    if($null -eq $doc -or $doc.IsEmpty -or -not $script:CamDocuments.IsCam($doc) -or [string]($script:Documents.GetPdmObject($doc)).Id -ne [string]$CamRow.PdmId){throw 'Cannot resolve the selected CAM.'}
    # Open only this selected document, then confirm actual active identity.
    $script:Documents.Open([ref]$doc)
    $null=Get-TsmEditorLiveDocument $CamRow ([string]$CamRow.PdmId)
    if([string]$script:Application.ActiveCommandFullName){throw 'Another TopSolid command is active.'}
    $script:Application.InvokeCommand('TopSolid.Cam.NC.Kernel.UI.Machines.Commands.ToolManagerCommand')
}
# Native mounted-instance transfer. No catalogue loading or guessed joint setters.
# Virtual tools are not physical candidates, but a uniquely verified virtual
# occurrence is not an unknown physical occupant. Keep the legacy library Add
# guard unchanged. Never infer ownership from a name, PDM ID or T number.
function Get-TsmNativeTransferUnlocated {
    param($Setup)
    $occurrences=@{}
    foreach($p in @($Setup.pockets)){
        foreach($tool in @(Get-TsmPocketToolEntries $p)){
            $key=[string]$tool.nativeToolKey
            if(-not $key){continue}
            if(-not $occurrences.ContainsKey($key)){$occurrences[$key]=@()}
            $occurrences[$key]=@($occurrences[$key])+@([pscustomobject]@{Pocket=$p;Tool=$tool})
        }
    }
    foreach($u in @($Setup.unlocatedTools | Where-Object {$null -ne $_})){
        $key=[string]$u.nativeToolKey
        $hits=@();if($key -and $occurrences.ContainsKey($key)){$hits=@($occurrences[$key])}
        if($hits.Count -eq 1){
            $p=$hits[0].Pocket;$tool=$hits[0].Tool
            if($p.carrierKind -eq 'virtual' -and (Test-TsmPocketVirtual $p) -and -not $p.pocketAmbiguous -and $p.nativePocketKey -and $p.nativeCarrierKey -and
               $u.toolPdmId -and $u.precisePdmId -and $u.toolPdmId -eq $tool.toolPdmId -and $u.precisePdmId -eq $tool.precisePdmId -and
               -not $u.logicalPosition -and -not $tool.logicalPosition){continue}
        }
        $u
    }
}
function Assert-TsmNativeTransferCoverage {
    param($Setup,[string]$Side,[string]$Action)
    $prefix=$Action+' blocked - '+$Side+' CAM '+[string]$Setup.cam+': '
    $failures=@($Setup.inventoryReadFailures|Where-Object {$_})
    if($Setup.inventoryCoverage -ne 'Complete' -or $Setup.virtualInventoryStatus -ne 'Enumerated' -or $failures.Count){
        throw ($prefix+'incomplete inventory (coverage='+$Setup.inventoryCoverage+', virtual='+$Setup.virtualInventoryStatus+', read failures='+($failures -join ', ')+').')
    }
}
# Physical pocket entries plus unresolved occurrences, including the latter in
# clipboard grid census, identity uniqueness and stale-snapshot checks. Verified
# virtual entries already appear in the pockets, so do not count them twice.
function Get-TsmNativeTransferTools {
    param($Setup)
    foreach($p in @($Setup.pockets)){Get-TsmPocketToolEntries $p}
    Get-TsmNativeTransferUnlocated $Setup
}
function Get-TsmNativeTurretStation {
    param($Tool)
    $pos=[string]$Tool.logicalPosition;$carrier=[string]$Tool.logicalCarrier
    if($carrier -match '^(TOURELLE|TURRET)(?:\s+[0-9]+)?$' -and $pos -match '^(T[1-9]\d*)(?:-P[1-9]\d*)?$'){return $Matches[1].ToUpperInvariant()}
    return ''
}
function Assert-TsmNativeTransferInventory {
    param($Setup,[string]$Side,[string]$Action,[object[]]$MasterScope=@())
    Assert-TsmNativeTransferCoverage $Setup $Side $Action
    $prefix=$Action+' blocked - '+$Side+' CAM '+[string]$Setup.cam+': '
    $unknown=@(Get-TsmNativeTransferUnlocated $Setup)
    # Only the read-only master can have unrelated, explicitly identified
    # dual-position tools left unresolved. Destination remains fail-closed.
    if($Side -eq 'Master' -and $MasterScope.Count -gt 0 -and $unknown.Count){
        $scopeStations=@($MasterScope|ForEach-Object {Get-TsmNativeTurretStation $_})
        $physical=@($Setup.pockets|ForEach-Object {Get-TsmPocketToolEntries $_})
        $unknownKeys=@($unknown|ForEach-Object {[string]$_.nativeToolKey})
        if(@($scopeStations|Where-Object {-not $_}).Count -eq 0){
            $unknown=@($unknown|Where-Object {
                $u=$_;$station=Get-TsmNativeTurretStation $u
                $same=@($MasterScope|Where-Object {$_.nativeToolKey -eq $u.nativeToolKey -or $_.toolPdmId -eq $u.toolPdmId -or $_.toolName -eq $u.toolName})
                $local=@($physical|Where-Object {$_.nativeToolKey -eq $u.nativeToolKey})
                -not ($station -and $u.logicalPosition -match '^T[1-9]\d*-P[1-9]\d*$' -and $u.nativeToolKey -and $u.toolPdmId -and $u.precisePdmId -and $u.toolName -and
                    $u.identityOrigin -ne 'Conflicting native identity' -and $station -notin $scopeStations -and $same.Count -eq 0 -and $local.Count -eq 0 -and
                    @($unknownKeys|Where-Object {$_ -eq $u.nativeToolKey}).Count -eq 1)
            })
        }
    }
    if($unknown.Count){
        $details=@($unknown|Select-Object -First 8|ForEach-Object {if($_.logicalPosition){[string]$_.logicalPosition+' ['+$_.nativeToolKey+']'}else{[string]$_.toolName+' ['+$_.nativeToolKey+']'}})
        throw ($prefix+$unknown.Count+' unlocated tool(s): '+($details -join ', ')+'. Physical ownership not verified; no transfer.')
    }
}
function Get-TsmNativeCopyCandidates {
    param($Source,$Target,[object[]]$Rows,[string[]]$Slots)
    if(-not $Source.camPdmId -or -not $Target.camPdmId -or $Source.camPdmId -eq $Target.camPdmId -or $Source.machine -ne $Target.machine){throw 'Choose two different live CAMs on the same machine.'}
    Assert-TsmNativeTransferCoverage $Source 'Master' 'Native copy'
    Assert-TsmNativeTransferInventory $Target 'Destination' 'Native copy'
    $all=@(Get-TsmNativeTransferTools $Source)
    $out=@()
    foreach($slot in @($Slots|Select-Object -Unique)){
        $r=@($Rows|Where-Object {$_.Slot -eq $slot})
        $a=@($Source.pockets|Where-Object {(Get-TsmPocketSlotKey $_) -eq $slot})
        $b=@($Target.pockets|Where-Object {(Get-TsmPocketSlotKey $_) -eq $slot})
        if($r.Count -ne 1 -or $r[0].Proposal -ne 'Add' -or $a.Count -ne 1 -or $b.Count -ne 1 -or $a[0].pocketAmbiguous -or $b[0].pocketAmbiguous -or (Test-TsmPocketVirtual $a[0]) -or (Test-TsmPocketVirtual $b[0]) -or $a[0].carrierKind -ne $b[0].carrierKind -or $a[0].carrierKind -notin @('magazine','toolholder') -or -not $a[0].nativePocketKey -or -not $b[0].nativePocketKey -or -not $a[0].nativeCarrierKey -or -not $b[0].nativeCarrierKey -or $a[0].toolCount -ne 1 -or $b[0].toolCount -ne 0 -or @($b[0].tools).Count){throw ('Not a verified empty destination: '+$slot)}
        $t=@(Get-TsmPocketToolEntries $a[0])
        if($t.Count -ne 1 -or -not $t[0].nativeToolKey -or -not $t[0].precisePdmId -or -not $t[0].toolPdmId -or -not $t[0].toolName){throw ('Unverified mounted instance: '+$slot)}
        # The grid currently has no proven native-id column. Never choose between duplicate names.
        if(@($all|Where-Object {$_.toolName -eq $t[0].toolName}).Count -ne 1){throw ('Duplicate master designation: '+$t[0].toolName+'. Native row identity is ambiguous; copy manually for now.')}
        $out+= [pscustomobject]@{Slot=$slot;SourcePocket=$a[0];TargetPocket=$b[0];Tool=$t[0]}
    }
    if(-not $out.Count){throw 'Select or queue at least one Add to an empty pocket.'}
    Assert-TsmNativeTransferInventory $Source 'Master' 'Native copy' @($out|ForEach-Object {$_.Tool})
    $existing=@(Get-TsmNativeTransferTools $Target)
    foreach($group in @($out|Group-Object {$_.Tool.toolPdmId})){
        $id=[string]$group.Name
        $needed=@($all|Where-Object {$_.toolPdmId -eq $id}).Count
        $present=@($existing|Where-Object {$_.toolPdmId -eq $id}).Count
        if(($present+$group.Count) -gt $needed){throw 'Tool already exists in destination; native copy would exceed the master quantity. Use Move or review the existing pocket.'}
    }
    return $out
}
function Get-TsmNativeCopyFingerprint {
    param($Setup)
    $list=@(foreach($p in @($Setup.pockets)){
        $ts=@(Get-TsmPocketToolEntries $p|ForEach-Object {('{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}|{8}|{9}' -f $_.nativeToolKey,$_.toolPdmId,$_.precisePdmId,$_.stickoutMm,$_.indexationDeg,$_.orientationDeg,$_.inclinationDeg,$_.logicalPosition,$_.logicalCarrier,$_.toolName)}|Sort-Object)
        '{0}|{1}|{2}|{3}|{4}' -f (Get-TsmPocketSlotKey $p),$p.nativePocketKey,$p.nativeCarrierKey,$p.toolCount,($ts -join ';')
    })
    foreach($u in @($Setup.unlocatedTools|Where-Object {$null -ne $_})){
        $list+= ('UNLOCATED|{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}|{8}|{9}' -f $u.nativeToolKey,$u.toolPdmId,$u.precisePdmId,$u.stickoutMm,$u.indexationDeg,$u.orientationDeg,$u.inclinationDeg,$u.logicalPosition,$u.logicalCarrier,$u.toolName)
    }
    return (($list|Sort-Object) -join [char]31)
}
function Get-TsmNativeManagerGrid {
    param($CamRow,[string]$CamId)
    $ErrorActionPreference='Stop'
    Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
    $command='TopSolid.Cam.NC.Kernel.UI.Machines.Commands.ToolManagerCommand'
    $pidValue=[int]$script:Application.ProcessId
    $root=[System.Windows.Automation.AutomationElement]::RootElement
    $pc=[System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty,$pidValue)
    $watch=[Diagnostics.Stopwatch]::StartNew()
    while($watch.ElapsedMilliseconds -lt 10000){
        if([string]$script:Application.ActiveCommandFullName -ceq $command){
            $null=Get-TsmEditorLiveDocument $CamRow $CamId
            $found=@()
            foreach($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children,$pc)){
                $titles=@('Gestionnaire d''outil','Gestionnaire d''outils','Tool Manager')
                $scope=@($w)
                $condition=[System.Windows.Automation.OrCondition]::new([System.Windows.Automation.Condition[]]@($titles|ForEach-Object {[System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::NameProperty,$_)}))
                $scope+=@($w.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition))
                foreach($d in $scope){
                    if($d.Current.Name -notin $titles -or $d.Current.IsOffscreen){continue}
                    $gridCondition=[System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::IsGridPatternAvailableProperty,$true)
                    foreach($g in $d.FindAll([System.Windows.Automation.TreeScope]::Descendants,$gridCondition)){
                        if($g.Current.IsOffscreen -or -not $g.Current.IsEnabled){continue}
                        $tp=$null;$gp=$null
                        if(-not $g.TryGetCurrentPattern([System.Windows.Automation.TablePattern]::Pattern,[ref]$tp) -or -not $g.TryGetCurrentPattern([System.Windows.Automation.GridPattern]::Pattern,[ref]$gp)){continue}
                        $headers=@($tp.Current.GetColumnHeaders());$cols=@()
                        for($i=0;$i -lt $headers.Count;$i++){if($headers[$i].Current.Name -match '^(Désignation|Designation|Description|Tool name|Nom de l.outil)(\s|$|,)'){$cols+=@($i)}}
                        if($cols.Count -eq 1 -and $headers.Count -eq $gp.Current.ColumnCount){$found+= [pscustomobject]@{Dialog=$d;Element=$g;Grid=$gp;NameColumn=$cols[0];Pid=$pidValue}}
                    }
                }
            }
            if($found.Count -eq 1){return $found[0]}
            if($found.Count -gt 1){throw 'Multiple native tool grids found; refusing keyboard input.'}
        }
        Start-Sleep -Milliseconds 200
    }
    throw 'Native Tool Manager grid not uniquely accessible through UI Automation. No keyboard input sent.'
}
function Get-TsmNativeGridCellValue {
    param($Element)
    $p=$null
    if($Element.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern,[ref]$p)){return [string]$p.Current.Value}
    return [string]$Element.Current.Name
}
function Select-TsmNativeCopyRows {
    param($Ui,[object[]]$Candidates,$Source)
    $ErrorActionPreference='Stop'
    $grid=$Ui.Grid;$wanted=@($Candidates|ForEach-Object {[string]$_.Tool.toolName})
    if($grid.Current.RowCount -gt 4096){throw 'Native grid exceeds selection safety limit.'}
    $matches=@();$toggles=@();$rows=@();$visibleNames=@()
    for($i=0;$i -lt $grid.Current.RowCount;$i++){
        $cell=$grid.GetItem($i,$Ui.NameColumn)
        $value=(Get-TsmNativeGridCellValue $cell).Trim()
        if($value){$visibleNames+=@($value)}
        $first=$grid.GetItem($i,0);$p=$null
        if(-not $first.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern,[ref]$p)){throw 'Tool selection checkboxes are not accessible; no copy attempted.'}
        $toggles+=@($p);$rows+=@($cell)
        if($value -in $wanted){$matches+= [pscustomobject]@{Index=$i;Name=$value}}
    }
    $expectedNames=@(Get-TsmNativeTransferTools $Source|ForEach-Object {[string]$_.toolName}|Where-Object {$_}|Sort-Object)
    if(($expectedNames -join [char]31) -cne (($visibleNames|Sort-Object) -join [char]31)){throw 'Native grid does not expose the complete mounted inventory. Select Tous types / All types and all carriers; no clipboard copy attempted.'}
    foreach($n in $wanted){if(@($matches|Where-Object {$_.Name -eq $n}).Count -ne 1){throw ('Cannot uniquely select native row: '+$n+'. Show all tool types in Tool Manager.') }}
    $indices=@($matches|ForEach-Object {$_.Index})
    for($i=0;$i -lt $toggles.Count;$i++){
        $want=($i -in $indices);$p=$toggles[$i];$actual=[string]$p.Current.ToggleState
        if($actual -notin @('On','Off')){throw 'Indeterminate native tool selection.'}
        if(($actual -eq 'On') -ne $want){$p.Toggle()}
    }
    for($i=0;$i -lt $toggles.Count;$i++){
        if(([string]$toggles[$i].Current.ToggleState -eq 'On') -ne ($i -in $indices)){throw 'Native checkbox readback does not match the requested tools.'}
    }
    $Ui|Add-Member -NotePropertyName SelectionToggles -NotePropertyValue @($toggles) -Force
    $Ui|Add-Member -NotePropertyName SelectionIndices -NotePropertyValue @($indices) -Force
    return $rows[$indices[0]]
}
function Clear-TsmNativePasteSelection {
    param($Ui,$Target)
    $ErrorActionPreference='Stop'
    $grid=$Ui.Grid;$names=@();$toggles=@()
    if($grid.Current.RowCount -gt 4096){throw 'Native grid exceeds selection safety limit.'}
    for($i=0;$i -lt $grid.Current.RowCount;$i++){
        $name=(Get-TsmNativeGridCellValue ($grid.GetItem($i,$Ui.NameColumn))).Trim()
        if($name){$names+=@($name)}
        $p=$null;$first=$grid.GetItem($i,0)
        if(-not $first.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern,[ref]$p)){throw 'Destination native checkboxes unavailable. No paste.'}
        if([string]$p.Current.ToggleState -notin @('On','Off')){throw 'Indeterminate destination selection. No paste.'}
        $toggles+=@($p)
    }
    $expected=@(Get-TsmNativeTransferTools $Target|ForEach-Object {[string]$_.toolName}|Where-Object {$_}|Sort-Object)
    if(($expected -join [char]31) -cne (($names|Sort-Object) -join [char]31)){throw 'Destination grid does not expose the complete inventory. No paste.'}
    foreach($p in $toggles){if([string]$p.Current.ToggleState -eq 'On'){$p.Toggle()}}
    foreach($p in $toggles){if([string]$p.Current.ToggleState -ne 'Off'){throw 'Destination checkbox selection could not be cleared. No paste.'}}
    $Ui|Add-Member -NotePropertyName SelectionToggles -NotePropertyValue @($toggles) -Force
    $Ui|Add-Member -NotePropertyName SelectionIndices -NotePropertyValue @() -Force
}
function Initialize-TsmNativeClipboard {
    if(-not ('TsmNativeClipboard48' -as [type])){
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class TsmNativeClipboard48 {
    [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
}
'@
    }
}
function Send-TsmNativeManagerKey {
    param($Ui,$Focus,$CamRow,[string]$CamId,[ValidateSet('^c','^v')][string]$Key)
    $ErrorActionPreference='Stop'
    Initialize-TsmNativeClipboard
    $script:Application.BringToFrontWindow();$Focus.SetFocus()
    $null=Get-TsmEditorLiveDocument $CamRow $CamId
    if([string]$script:Application.ActiveCommandFullName -cne 'TopSolid.Cam.NC.Kernel.UI.Machines.Commands.ToolManagerCommand'){throw 'Native Tool Manager command changed.'}
    [uint32]$fgPid=0;$null=[TsmNativeClipboard48]::GetWindowThreadProcessId([TsmNativeClipboard48]::GetForegroundWindow(),[ref]$fgPid)
    if($fgPid -ne $Ui.Pid){throw 'TopSolid is not the foreground process.'}
    $focusNow=[System.Windows.Automation.AutomationElement]::FocusedElement;$inside=$false
    for($i=0;$i -lt 40 -and $null -ne $focusNow;$i++){
        if($focusNow.Equals($Ui.Element)){$inside=$true;break}
        $focusNow=[System.Windows.Automation.TreeWalker]::RawViewWalker.GetParent($focusNow)
    }
    if(-not $inside){throw 'Keyboard focus is not inside the verified native tool grid.'}
    if($Key -in @('^c','^v')){
        for($i=0;$i -lt $Ui.SelectionToggles.Count;$i++){
            $state=[string]$Ui.SelectionToggles[$i].Current.ToggleState
            if($state -notin @('On','Off') -or (($state -eq 'On') -ne ($i -in $Ui.SelectionIndices))){throw 'Native selection changed after focus.'}
        }
    }
    [Windows.Forms.SendKeys]::SendWait($Key)
}
# Read the exact target document for link snapshots, without requiring the
# destination tab to be foreground while the master is being copied.
function Get-TsmNativeTransferReadDocument {
    param($CamRow,[string]$CamId)
    if($null -eq $CamRow -or -not $CamRow.IdObject -or $CamRow.PdmId -ne $CamId){throw 'CAM selection changed. Compare again.'}
    $doc=$script:Documents.GetDocument($CamRow.IdObject)
    if($null -eq $doc -or $doc.IsEmpty -or -not $script:CamDocuments.IsCam($doc) -or [string]($script:Documents.GetPdmObject($doc)).Id -ne $CamId){throw 'Cannot resolve exact CAM for read-only operation link snapshot.'}
    return $doc
}
function Invoke-TsmNativeCopyStage {
    param($SourceRow,$TargetRow,$PreviousSource,$PreviousTarget,[string[]]$Slots)
    $ErrorActionPreference='Stop'
    if([string]$script:Application.ActiveCommandFullName){throw 'Close the active TopSolid command first.'}
    $s=Get-TsmPocketLiveSetup $SourceRow;$t=Get-TsmPocketLiveSetup $TargetRow
    if($s.camPdmId -ne $PreviousSource.camPdmId -or $t.camPdmId -ne $PreviousTarget.camPdmId -or (Get-TsmNativeCopyFingerprint $s) -cne (Get-TsmNativeCopyFingerprint $PreviousSource) -or (Get-TsmNativeCopyFingerprint $t) -cne (Get-TsmNativeCopyFingerprint $PreviousTarget)){throw 'Live setup changed; compare again.'}
    $c=@(Get-TsmNativeCopyCandidates $s $t @(Compare-TsmPocketSetups $s $t) $Slots)
    $doc=Get-TsmNativeTransferReadDocument $TargetRow $t.camPdmId
    $links=Get-TsmAddOperationLinks $doc
    Open-TsmNativeToolManager $SourceRow
    $ui=Get-TsmNativeManagerGrid $SourceRow $s.camPdmId
    $focus=Select-TsmNativeCopyRows $ui $c $s
    Initialize-TsmNativeClipboard
    $old=[TsmNativeClipboard48]::GetClipboardSequenceNumber()
    Send-TsmNativeManagerKey $ui $focus $SourceRow $s.camPdmId '^c'
    $watch=[Diagnostics.Stopwatch]::StartNew()
    while([TsmNativeClipboard48]::GetClipboardSequenceNumber() -eq $old -and $watch.ElapsedMilliseconds -lt 3000){Start-Sleep -Milliseconds 100}
    $seq=[TsmNativeClipboard48]::GetClipboardSequenceNumber()
    if($seq -eq $old){throw 'Native clipboard change not verified. Nothing pasted.'}
    $data=[Windows.Forms.Clipboard]::GetDataObject();$formats=@($data.GetFormats($false))
    Write-Log ('Native copy clipboard formats: '+($formats -join ', ')) 'INFO'
    if(-not @($formats|Where-Object {$_ -notin @('Text','UnicodeText','OEMText','Csv','HTML Format','Rich Text Format','System.String','Locale','StringFormat')}).Count){throw 'Clipboard contains no non-text native format. Nothing pasted.'}
    if([TsmNativeClipboard48]::GetClipboardSequenceNumber() -ne $seq){throw 'Clipboard changed during inspection.'}
    return [pscustomobject]@{Source=$s;Target=$t;Candidates=$c;Slots=$Slots;Sequence=$seq;Links=$links;Phase='Copied'}
}
function Invoke-TsmNativePasteStage {
    param($Session,$SourceRow,$TargetRow)
    $ErrorActionPreference='Stop'
    if($Session.Phase -ne 'Copied'){throw 'No verified clipboard transfer pending.'}
    if([string]$script:Application.ActiveCommandFullName){throw 'Close the master Tool Manager without changes first.'}
    Initialize-TsmNativeClipboard
    if([TsmNativeClipboard48]::GetClipboardSequenceNumber() -ne $Session.Sequence){throw 'Clipboard changed. Start a new transfer.'}
    $s=Get-TsmPocketLiveSetup $SourceRow;$t=Get-TsmPocketLiveSetup $TargetRow
    if($s.camPdmId -ne $Session.Source.camPdmId -or $t.camPdmId -ne $Session.Target.camPdmId -or (Get-TsmNativeCopyFingerprint $s) -cne (Get-TsmNativeCopyFingerprint $Session.Source) -or (Get-TsmNativeCopyFingerprint $t) -cne (Get-TsmNativeCopyFingerprint $Session.Target)){throw 'Source or destination changed. No paste.'}
    $null=Get-TsmNativeCopyCandidates $s $t @(Compare-TsmPocketSetups $s $t) $Session.Slots
    $doc=Get-TsmNativeTransferReadDocument $TargetRow $t.camPdmId
    if((Get-TsmAddOperationLinks $doc) -cne $Session.Links){throw 'Destination operation links changed.'}
    Open-TsmNativeToolManager $TargetRow
    $ui=Get-TsmNativeManagerGrid $TargetRow $t.camPdmId
    Clear-TsmNativePasteSelection $ui $t
    if([TsmNativeClipboard48]::GetClipboardSequenceNumber() -ne $Session.Sequence){throw 'Clipboard changed. No paste.'}
    # TopSolid owns the confirmation and undo sequence. Do not auto-accept it.
    $Session.Phase='Paste requested'
    Send-TsmNativeManagerKey $ui $ui.Element $TargetRow $t.camPdmId '^v'
}
function Test-TsmNativePasteResult {
    param($Session,$SourceRow,$TargetRow)
    $ErrorActionPreference='Stop'
    if([string]$script:Application.ActiveCommandFullName){throw 'Accept or cancel the native Tool Manager first.'}
    $s=Get-TsmPocketLiveSetup $SourceRow;$t=Get-TsmPocketLiveSetup $TargetRow
    Assert-TsmNativeTransferInventory $s 'Master' 'Verify native copy' @($Session.Candidates|ForEach-Object {$_.Tool})
    Assert-TsmNativeTransferInventory $t 'Destination' 'Verify native copy'
    if($s.camPdmId -ne $Session.Source.camPdmId -or $t.camPdmId -ne $Session.Target.camPdmId -or (Get-TsmNativeCopyFingerprint $s) -cne (Get-TsmNativeCopyFingerprint $Session.Source)){throw 'Master or destination identity changed.'}
    $doc=Get-TsmEditorLiveDocument $TargetRow $t.camPdmId
    if((Get-TsmAddOperationLinks $doc) -cne $Session.Links){throw 'Operation links changed. Inspect and undo the native paste if needed.'}
    foreach($old in @($Session.Target.pockets)){
        $slot=Get-TsmPocketSlotKey $old;$new=@($t.pockets|Where-Object {(Get-TsmPocketSlotKey $_) -eq $slot})
        if($new.Count -ne 1){throw 'Pocket topology changed; inspect destination.'}
        $candidate=@($Session.Candidates|Where-Object {$_.Slot -eq $slot})
        if($candidate.Count -eq 0){
            if((Get-TsmNativeCopyFingerprint ([pscustomobject]@{pockets=@($old)})) -cne (Get-TsmNativeCopyFingerprint ([pscustomobject]@{pockets=@($new[0])}))){throw ('Unexpected change outside requested pockets: '+$slot)}
        }else{
            $actual=@(Get-TsmPocketToolEntries $new[0]);$master=$candidate[0].Tool
            if($new[0].toolCount -ne 1 -or $actual.Count -ne 1){throw ('Requested tool not uniquely mounted: '+$slot)}
            Assert-TsmAddLoadedIdentity $actual[0] $master
            if(-not (Test-TsmAddStickoutMatches $actual[0].stickoutMm $master.stickoutMm)){throw ('Reported length differs at '+$slot)}
            foreach($f in @('indexationDeg','orientationDeg','inclinationDeg')){if(-not (Test-TsmMountAngleMatches $actual[0].$f $master.$f)){throw ('Reported angle differs at '+$slot)}}
        }
    }
    if(@($t.pockets).Count -ne @($Session.Target.pockets).Count){throw 'Pocket topology changed.'}
    return 'Native copy verified: requested pocket identities, PDM revisions, reported length/angles and existing operation links. Actual articulation values and offsets not certified; no automatic save.'
}

function Get-TsmVerifiedMoveCandidate {
    param($Source,$Target,[object[]]$Rows,[string]$Slot)
    if(-not $Source.camPdmId -or -not $Target.camPdmId -or $Source.camPdmId -eq $Target.camPdmId -or $Source.machine -ne $Target.machine){throw 'Choose two different live CAMs on the same machine.'}
    $r=@($Rows|Where-Object {$_.Slot -eq $Slot})
    if($r.Count -ne 1 -or $r[0].Proposal -ne 'Move / reassign' -or -not $r[0].MoveFrom -or $r[0].TargetCount -ne 0){throw 'Move requires a Move / reassign proposal. For an Add (missing tool), use Copy selected (TEST). No swap or replacement.'}
    Assert-TsmNativeTransferCoverage $Source 'Master' 'Move'
    Assert-TsmNativeTransferInventory $Target 'Destination' 'Move'
    $from=[string]$r[0].MoveFrom
    $sp=@($Source.pockets|Where-Object {(Get-TsmPocketSlotKey $_) -eq $Slot})
    $tp=@($Target.pockets|Where-Object {(Get-TsmPocketSlotKey $_) -eq $Slot})
    $old=@($Target.pockets|Where-Object {(Get-TsmPocketSlotKey $_) -eq $from})
    $masterOld=@($Source.pockets|Where-Object {(Get-TsmPocketSlotKey $_) -eq $from})
    if($sp.Count -ne 1 -or $tp.Count -ne 1 -or $old.Count -ne 1 -or $masterOld.Count -ne 1 -or $masterOld[0].toolCount -ne 0){throw 'Move would vacate a pocket still needed by master; no automatic move.'}
    foreach($p in @($sp[0],$tp[0],$old[0],$masterOld[0])){
        if($p.pocketAmbiguous -or (Test-TsmPocketVirtual $p) -or $p.carrierKind -notin @('magazine','toolholder') -or -not $p.nativePocketKey -or -not $p.nativeCarrierKey){throw 'Physical pocket not verified.'}
    }
    if($tp[0].nativeCarrierKey -ne $old[0].nativeCarrierKey -or $sp[0].carrierKind -ne $tp[0].carrierKind -or $tp[0].toolCount -ne 0 -or @($tp[0].tools).Count -or $old[0].toolCount -ne 1 -or $sp[0].toolCount -ne 1){throw 'Only same-carrier moves into empty pockets are supported.'}
    $master=@(Get-TsmPocketToolEntries $sp[0]);$tool=@(Get-TsmPocketToolEntries $old[0])
    if($master.Count -ne 1 -or $tool.Count -ne 1 -or -not $master[0].nativeToolKey -or -not $tool[0].nativeToolKey -or -not $master[0].toolPdmId -or -not $master[0].precisePdmId -or $master[0].toolPdmId -ne $tool[0].toolPdmId -or $master[0].precisePdmId -ne $tool[0].precisePdmId){throw 'Move tool identity/revision not verified.'}
    if(-not (Test-TsmAddStickoutMatches $master[0].stickoutMm $tool[0].stickoutMm)){throw 'Move also needs mounting adjustment; manual review.'}
    foreach($f in @('indexationDeg','orientationDeg','inclinationDeg')){if(-not (Test-TsmMountAngleMatches $master[0].$f $tool[0].$f)){throw 'Move also needs mounting angle adjustment; manual review.'}}
    # For turret moves, verify both stations using independent native logical evidence.
    Assert-TsmNativeTransferInventory $Source 'Master' 'Move' @($master[0],[pscustomobject]@{logicalPosition=$tool[0].logicalPosition;logicalCarrier=$tool[0].logicalCarrier})
    foreach($setup in @($Source,$Target)){
        $copies=@(Get-TsmNativeTransferTools $setup|Where-Object {$_.toolPdmId -eq $master[0].toolPdmId})
        if($copies.Count -ne 1){throw 'Duplicate PDM instances; automatic move ambiguous.'}
    }
    return [pscustomobject]@{SourcePocket=$sp[0];TargetPocket=$tp[0];OldPocket=$old[0];Master=$master[0];Tool=$tool[0]}
}
function Invoke-TsmVerifiedSingleMove {
    param($SourceRow,$TargetRow,$PreviousSource,$PreviousTarget,[string]$Slot)
    $ErrorActionPreference='Stop'
    if([string]$script:Application.ActiveCommandFullName){throw 'Close the active native command first.'}
    $s=Get-TsmPocketLiveSetup $SourceRow;$t=Get-TsmPocketLiveSetup $TargetRow
    if($s.camPdmId -ne $PreviousSource.camPdmId -or $t.camPdmId -ne $PreviousTarget.camPdmId -or (Get-TsmNativeCopyFingerprint $s) -cne (Get-TsmNativeCopyFingerprint $PreviousSource) -or (Get-TsmNativeCopyFingerprint $t) -cne (Get-TsmNativeCopyFingerprint $PreviousTarget)){throw 'Setup changed; compare again.'}
    $c=Get-TsmVerifiedMoveCandidate $s $t @(Compare-TsmPocketSetups $s $t) $Slot
    $doc=Get-TsmEditorLiveDocument $TargetRow $t.camPdmId
    $api=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Pockets
    $links=Get-TsmAddOperationLinks $doc
    $other=[pscustomobject]@{pockets=@($t.pockets|Where-Object {$_.nativePocketKey -notin @($c.OldPocket.nativePocketKey,$c.TargetPocket.nativePocketKey)})}
    $finger=Get-TsmAddPocketFingerprint $doc $other $api
    $started=$false
    try{
        if(-not $script:Application.StartModification('Tool Sync - move one verified mounted tool',$true)){throw 'TopSolid refused the modification.'}
        $started=$true;$script:Documents.EnsureIsDirty([ref]$doc)
        if([string]($script:Documents.GetPdmObject($doc)).Id -ne $t.camPdmId){throw 'Destination identity changed.'}
        $from=Get-TsmAddPocket $doc $c.OldPocket $api;$to=Get-TsmAddPocket $doc $c.TargetPocket $api
        $tools=@($api.GetTool($from)|Where-Object {$null -ne $_ -and -not $_.IsEmpty})
        if($tools.Count -ne 1 -or (Get-CamElementCacheKey $tools[0]) -ne $c.Tool.nativeToolKey -or @($api.GetTool($to)|Where-Object {$null -ne $_ -and -not $_.IsEmpty}).Count){throw 'Source occurrence or empty destination changed.'}
        if((Get-TsmAddOperationLinks $doc) -cne $links -or (Get-TsmAddPocketFingerprint $doc $other $api) -cne $finger){throw 'Other pockets or links changed before Move.'}
        $api.SetToolInPocket($tools[0],$to)
        $from=Get-TsmAddPocket $doc $c.OldPocket $api;$to=Get-TsmAddPocket $doc $c.TargetPocket $api
        $after=@($api.GetTool($to)|Where-Object {$null -ne $_ -and -not $_.IsEmpty})
        if(@($api.GetTool($from)|Where-Object {$null -ne $_ -and -not $_.IsEmpty}).Count -or $after.Count -ne 1 -or (Get-CamElementCacheKey $after[0]) -ne $c.Tool.nativeToolKey){throw 'Native move did not retain the same occurrence and empty its old pocket.'}
        $pdm=Resolve-CamPdmObjectId ($script:CamTools.GetPdmId($after[0]))
        if($null -eq $pdm -or [string]$pdm.Id -ne $c.Master.toolPdmId){throw 'Moved tool identity changed.'}
        $actual=Get-TsmPocketLiveEvidence $after[0] ([string]$pdm.Id)
        Assert-TsmAddLoadedIdentity $actual $c.Master
        if(-not (Test-TsmAddStickoutMatches $actual.stickoutMm $c.Master.stickoutMm)){throw 'Reported mounting length changed.'}
        foreach($f in @('indexationDeg','orientationDeg','inclinationDeg')){if(-not (Test-TsmMountAngleMatches $actual.$f $c.Master.$f)){throw 'Reported mounting angle changed.'}}
        if((Get-TsmAddOperationLinks $doc) -cne $links -or (Get-TsmAddPocketFingerprint $doc $other $api) -cne $finger){throw 'Existing operation links or other pockets changed.'}
        $script:Application.EndModification($true,$true);$started=$false
        return ('Moved same native occurrence from '+$c.OldPocket.pocket+' to '+$c.TargetPocket.pocket+'. Operation links unchanged. No automatic save; verify actual mounting and toolpaths.')
    }catch{
        $failure=$_.Exception.Message
        if($started){try{$script:Application.EndModification($false,$false)}catch{throw ('Move failed; rollback unconfirmed. Inspect destination: '+$failure+' | '+$_.Exception.Message)}}
        throw $failure
    }
}

function Show-TsmPocketSetup {
    if(-not $script:CamConnected){throw 'Connect TopSolid CAM first.'}
    $choices=@(Get-TsmPocketProjectChoices)
    if($choices.Count -eq 0){throw 'No accessible TopSolid projects. Refresh the PDM connection first.'}
    $state=[pscustomobject]@{
        Source=$null;Target=$null;SourceLive=$true;Rows=@();Machine='';Queued=@()
        Loading=$true;ProjectCache=@{};SourceMode='Live';SavedMaster='';Picked=@{};Rendering=$false
        SourceCams=@();TargetCams=@();EditorSession=$null;NativeCopySession=$null
    }
    $window=New-Object System.Windows.Forms.Form
    $window.Text='Tool Sync - Master / Destination (Native Copy TEST)'
    $window.Width=1240;$window.Height=730;$window.StartPosition='CenterParent';$window.MinimumSize=New-Object System.Drawing.Size(1050,580)
    $window.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $window.Tag=$state
    $layout=New-Object System.Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill';$layout.ColumnCount=1;$layout.RowCount=8
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,43)))|Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,43)))|Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,47)))|Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,38)))|Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent,100)))|Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,47)))|Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',43)))|Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',38)))|Out-Null
    $window.Controls.Add($layout)
    $sourceBar=New-Object System.Windows.Forms.FlowLayoutPanel;$sourceBar.Dock='Fill';$sourceBar.WrapContents=$false;$sourceBar.AutoScroll=$true;$layout.Controls.Add($sourceBar,0,0)
    $srcLabel=New-Object System.Windows.Forms.Label;$srcLabel.Text='MASTER / SOURCE';$srcLabel.AutoSize=$true;$srcLabel.Margin=New-Object System.Windows.Forms.Padding(8,12,7,0);$sourceBar.Controls.Add($srcLabel)
    $sourceProjectLabel=New-Object System.Windows.Forms.Label;$sourceProjectLabel.Text='Find project:';$sourceProjectLabel.AutoSize=$true;$sourceProjectLabel.Margin=New-Object System.Windows.Forms.Padding(2,12,2,0);$sourceBar.Controls.Add($sourceProjectLabel)
    $sourceProjectFind=New-Object System.Windows.Forms.TextBox;$sourceProjectFind.Width=105;$sourceProjectFind.Margin=New-Object System.Windows.Forms.Padding(2,7,4,0);$sourceBar.Controls.Add($sourceProjectFind)
    $sourceProject=New-Object System.Windows.Forms.ComboBox;$sourceProject.DropDownStyle='DropDownList';$sourceProject.Width=175;$sourceProject.DisplayMember='Name';$sourceBar.Controls.Add($sourceProject)
    $sourceCamLabel=New-Object System.Windows.Forms.Label;$sourceCamLabel.Text='Find CAM:';$sourceCamLabel.AutoSize=$true;$sourceCamLabel.Margin=New-Object System.Windows.Forms.Padding(2,12,2,0);$sourceBar.Controls.Add($sourceCamLabel)
    $sourceCamFind=New-Object System.Windows.Forms.TextBox;$sourceCamFind.Width=112;$sourceCamFind.Margin=New-Object System.Windows.Forms.Padding(2,7,4,0);$sourceBar.Controls.Add($sourceCamFind)
    $sourceCombo=New-Object System.Windows.Forms.ComboBox;$sourceCombo.DropDownStyle='DropDownList';$sourceCombo.Width=255;$sourceCombo.DisplayMember='Name';$sourceBar.Controls.Add($sourceCombo)
    $sourceHint=New-Object System.Windows.Forms.Label;$sourceHint.AutoSize=$true;$sourceHint.Text='Project / CAM';$sourceHint.Margin=New-Object System.Windows.Forms.Padding(9,12,0,0);$sourceBar.Controls.Add($sourceHint)
    $targetBar=New-Object System.Windows.Forms.FlowLayoutPanel;$targetBar.Dock='Fill';$targetBar.WrapContents=$false;$targetBar.AutoScroll=$true;$layout.Controls.Add($targetBar,0,1)
    $targetLabel=New-Object System.Windows.Forms.Label;$targetLabel.Text='DESTINATION CAM';$targetLabel.AutoSize=$true;$targetLabel.Margin=New-Object System.Windows.Forms.Padding(8,12,7,0);$targetBar.Controls.Add($targetLabel)
    $targetProjectLabel=New-Object System.Windows.Forms.Label;$targetProjectLabel.Text='Find project:';$targetProjectLabel.AutoSize=$true;$targetProjectLabel.Margin=New-Object System.Windows.Forms.Padding(2,12,2,0);$targetBar.Controls.Add($targetProjectLabel)
    $targetProjectFind=New-Object System.Windows.Forms.TextBox;$targetProjectFind.Width=105;$targetProjectFind.Margin=New-Object System.Windows.Forms.Padding(2,7,4,0);$targetBar.Controls.Add($targetProjectFind)
    $targetProject=New-Object System.Windows.Forms.ComboBox;$targetProject.DropDownStyle='DropDownList';$targetProject.Width=175;$targetProject.DisplayMember='Name';$targetBar.Controls.Add($targetProject)
    $targetCamLabel=New-Object System.Windows.Forms.Label;$targetCamLabel.Text='Find CAM:';$targetCamLabel.AutoSize=$true;$targetCamLabel.Margin=New-Object System.Windows.Forms.Padding(2,12,2,0);$targetBar.Controls.Add($targetCamLabel)
    $targetCamFind=New-Object System.Windows.Forms.TextBox;$targetCamFind.Width=112;$targetCamFind.Margin=New-Object System.Windows.Forms.Padding(2,7,4,0);$targetBar.Controls.Add($targetCamFind)
    $targetCombo=New-Object System.Windows.Forms.ComboBox;$targetCombo.DropDownStyle='DropDownList';$targetCombo.Width=255;$targetCombo.DisplayMember='Name';$targetBar.Controls.Add($targetCombo)
    $btnUseCurrent=New-Object System.Windows.Forms.Button;$btnUseCurrent.Text='Use CAM tab selection';$btnUseCurrent.AutoSize=$true;$targetBar.Controls.Add($btnUseCurrent)
    $actions=New-Object System.Windows.Forms.FlowLayoutPanel;$actions.Dock='Fill';$actions.WrapContents=$false;$actions.AutoScroll=$true
    $actions.Padding=New-Object System.Windows.Forms.Padding(6,4,3,0);$layout.Controls.Add($actions,0,2)
    $btnCompare=New-Object System.Windows.Forms.Button;$btnCompare.Text='Compare setups';$btnCompare.AutoSize=$true;$actions.Controls.Add($btnCompare)
    $btnSwap=New-Object System.Windows.Forms.Button;$btnSwap.Text='Reverse direction';$btnSwap.AutoSize=$true;$actions.Controls.Add($btnSwap)
    $btnLoad=New-Object System.Windows.Forms.Button;$btnLoad.Text='Load saved master...';$btnLoad.AutoSize=$true;$actions.Controls.Add($btnLoad)
    $btnLive=New-Object System.Windows.Forms.Button;$btnLive.Text='Use live source';$btnLive.AutoSize=$true;$btnLive.Enabled=$false;$actions.Controls.Add($btnLive)
    $btnSave=New-Object System.Windows.Forms.Button;$btnSave.Text='Save master setup...';$btnSave.AutoSize=$true;$actions.Controls.Add($btnSave)
    $btnRefresh=New-Object System.Windows.Forms.Button;$btnRefresh.Text='Refresh CAM lists';$btnRefresh.AutoSize=$true;$actions.Controls.Add($btnRefresh)
    $btnDiag=New-Object System.Windows.Forms.Button;$btnDiag.Text='Export inventory diagnostic';$btnDiag.AutoSize=$true;$btnDiag.Enabled=$false;$actions.Controls.Add($btnDiag)
    $btnMountDiag=New-Object System.Windows.Forms.Button;$btnMountDiag.Text='Export mounting diagnostic';$btnMountDiag.AutoSize=$true;$actions.Controls.Add($btnMountDiag)
    $note=New-Object System.Windows.Forms.Label;$note.AutoSize=$true;$note.Margin=New-Object System.Windows.Forms.Padding(10,9,3,0)
    $note.Text='Native copy / move TEST';$note.ForeColor=[Drawing.Color]::DarkRed;$actions.Controls.Add($note)
    $filterBar=New-Object System.Windows.Forms.FlowLayoutPanel
    $filterBar.Dock='Fill';$filterBar.WrapContents=$false;$filterBar.AutoScroll=$true
    $filterBar.Padding=New-Object System.Windows.Forms.Padding(8,5,3,1)
    $layout.Controls.Add($filterBar,0,3)
    $searchLabel=New-Object System.Windows.Forms.Label
    $searchLabel.Text='Find:';$searchLabel.AutoSize=$true;$searchLabel.Margin=New-Object System.Windows.Forms.Padding(0,6,3,0)
    $filterBar.Controls.Add($searchLabel)
    $pocketSearch=New-Object System.Windows.Forms.TextBox
    $pocketSearch.Width=165;$pocketSearch.Margin=New-Object System.Windows.Forms.Padding(1,2,14,0)
    $filterBar.Controls.Add($pocketSearch)
    $hideEmpty=New-Object System.Windows.Forms.CheckBox
    $hideEmpty.Text='Hide empty on both';$hideEmpty.Checked=$true;$hideEmpty.AutoSize=$true
    $hideEmpty.Margin=New-Object System.Windows.Forms.Padding(3,5,16,0);$filterBar.Controls.Add($hideEmpty)
    $showVirtual=New-Object System.Windows.Forms.CheckBox
    $showVirtual.Text='Virtual magazine';$showVirtual.Checked=$false;$showVirtual.AutoSize=$true
    $showVirtual.Margin=New-Object System.Windows.Forms.Padding(3,5,16,0);$filterBar.Controls.Add($showVirtual)
    $showTurret=New-Object System.Windows.Forms.CheckBox
    $showTurret.Text='Turret / spindle';$showTurret.Checked=$true;$showTurret.AutoSize=$true
    $showTurret.Margin=New-Object System.Windows.Forms.Padding(3,5,10,0);$filterBar.Controls.Add($showTurret)
    $showMagazine=New-Object System.Windows.Forms.CheckBox
    $showMagazine.Text='Magazine';$showMagazine.Checked=$true;$showMagazine.AutoSize=$true
    $showMagazine.Margin=New-Object System.Windows.Forms.Padding(3,5,10,0);$filterBar.Controls.Add($showMagazine)
    $visibleLabel=New-Object System.Windows.Forms.Label
    $visibleLabel.AutoSize=$true;$visibleLabel.Text='0 displayed';$visibleLabel.Margin=New-Object System.Windows.Forms.Padding(3,6,0,0)
    $filterBar.Controls.Add($visibleLabel)
    $grid=New-Object System.Windows.Forms.DataGridView;$grid.Dock='Fill';$grid.ReadOnly=$false;$grid.AllowUserToAddRows=$false;$grid.RowHeadersVisible=$false
    $grid.MultiSelect=$true;$grid.SelectionMode='FullRowSelect';$grid.AutoSizeColumnsMode='Fill';$grid.AllowUserToDeleteRows=$false
    $grid.DefaultCellStyle.WrapMode=[System.Windows.Forms.DataGridViewTriState]::True
    $pick=New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
    $pick.Name='Choose';$pick.HeaderText='Pick';$pick.FillWeight=38;$pick.ThreeState=$false
    [void]$grid.Columns.Add($pick)
    foreach($column in @(@('Slot','Pocket',72),@('SourceTool','Source tool',200),@('TargetTool','Destination tool',190),@('Action','Status',85),@('Proposal','Plan',115),@('Reason','Explanation',250))){
        [void]$grid.Columns.Add($column[0],$column[1]);$grid.Columns[$column[0]].FillWeight=$column[2];$grid.Columns[$column[0]].ReadOnly=$true
    }
    $layout.Controls.Add($grid,0,4)
    $transferBar=New-Object System.Windows.Forms.FlowLayoutPanel;$transferBar.Dock='Fill';$transferBar.WrapContents=$false;$transferBar.AutoScroll=$true
    $transferBar.Padding=New-Object System.Windows.Forms.Padding(8,7,3,2);$layout.Controls.Add($transferBar,0,5)
    $btnOne=New-Object System.Windows.Forms.Button;$btnOne.Text='Queue one';$btnOne.AutoSize=$true;$btnOne.Enabled=$false;$transferBar.Controls.Add($btnOne)
    $btnSelected=New-Object System.Windows.Forms.Button;$btnSelected.Text='Queue selected';$btnSelected.AutoSize=$true;$btnSelected.Enabled=$false;$transferBar.Controls.Add($btnSelected)
    $btnAll=New-Object System.Windows.Forms.Button;$btnAll.Text='Queue all proposals (visible)';$btnAll.AutoSize=$true;$btnAll.Enabled=$false;$transferBar.Controls.Add($btnAll)
    $btnClear=New-Object System.Windows.Forms.Button;$btnClear.Text='Clear queue';$btnClear.AutoSize=$true;$btnClear.Enabled=$false;$transferBar.Controls.Add($btnClear)
    $btnPlan=New-Object System.Windows.Forms.Button;$btnPlan.Text='Export plan...';$btnPlan.AutoSize=$true;$btnPlan.Enabled=$false;$transferBar.Controls.Add($btnPlan)
    $btnApplyAdd=New-Object System.Windows.Forms.Button;$btnApplyAdd.Text='Library Add (TEST)';$btnApplyAdd.AutoSize=$true;$btnApplyAdd.Enabled=$false;$transferBar.Controls.Add($btnApplyAdd)
    $queuedLabel=New-Object System.Windows.Forms.Label;$queuedLabel.AutoSize=$true;$queuedLabel.Margin=New-Object System.Windows.Forms.Padding(13,6,0,0)
    $queuedLabel.Text='0 queued | NOT applied';$queuedLabel.ForeColor=[Drawing.Color]::DarkRed;$transferBar.Controls.Add($queuedLabel)
    $status=New-Object System.Windows.Forms.Label;$status.Dock='Fill';$status.AutoEllipsis=$true;$status.Margin=New-Object System.Windows.Forms.Padding(10,8,4,0)
    $status.Text='Compare two CAM setups, then queue one, several or all proposed changes. Draft only; TopSolid stays unchanged.';$layout.Controls.Add($status,0,7)
    $editorBar=New-Object System.Windows.Forms.FlowLayoutPanel;$editorBar.Dock='Fill';$editorBar.WrapContents=$false;$editorBar.AutoScroll=$true;$editorBar.Padding=New-Object System.Windows.Forms.Padding(8,4,3,0);$layout.Controls.Add($editorBar,0,6)
    $btnAbortNative=New-Object System.Windows.Forms.Button;$btnAbortNative.Text='End copy session';$btnAbortNative.AutoSize=$true;$btnAbortNative.Enabled=$false;$editorBar.Controls.Add($btnAbortNative)
    $btnNativeMove=New-Object System.Windows.Forms.Button;$btnNativeMove.Text='Move one (TEST)';$btnNativeMove.AutoSize=$true;$editorBar.Controls.Add($btnNativeMove)
    $btnNativeCopy=New-Object System.Windows.Forms.Button;$btnNativeCopy.Text='Copy selected (TEST)';$btnNativeCopy.AutoSize=$true;$editorBar.Controls.Add($btnNativeCopy)
    $btnNativeSource=New-Object System.Windows.Forms.Button;$btnNativeSource.Text='1. Master Tool Manager';$btnNativeSource.AutoSize=$true;$editorBar.Controls.Add($btnNativeSource)
    $btnNativeTarget=New-Object System.Windows.Forms.Button;$btnNativeTarget.Text='2. Destination Tool Manager';$btnNativeTarget.AutoSize=$true;$editorBar.Controls.Add($btnNativeTarget)
    $btnEditMounted=New-Object System.Windows.Forms.Button;$btnEditMounted.Text='Edit mounted tool (TEST)';$btnEditMounted.AutoSize=$true;$btnEditMounted.Enabled=$false;$editorBar.Controls.Add($btnEditMounted)
    $btnProbeEditor=New-Object System.Windows.Forms.Button;$btnProbeEditor.Text='Export editor controls';$btnProbeEditor.AutoSize=$true;$btnProbeEditor.Enabled=$false;$editorBar.Controls.Add($btnProbeEditor)
    $btnFinishEditor=New-Object System.Windows.Forms.Button;$btnFinishEditor.Text='Finish / verify edit';$btnFinishEditor.AutoSize=$true;$btnFinishEditor.Enabled=$false;$editorBar.Controls.Add($btnFinishEditor)
    $editorHint=New-Object System.Windows.Forms.Label;$editorHint.AutoSize=$true;$editorHint.Text='Copy mounted tools natively, then compare again.';$editorHint.Margin=New-Object System.Windows.Forms.Padding(8,8,0,0);$editorBar.Controls.Add($editorHint)
    # Project choices are completely independent from the main CAM tab and
    # from one another. Only the chosen project is scanned, on demand.
    foreach($p in $choices){
        [void]$sourceProject.Items.Add($p)
        [void]$targetProject.Items.Add($p)
    }
    $filterCams={
        param($camCombo,[object[]]$allCams,[string]$query,$preferred,[bool]$first)
        # List mutation is suppressed from SelectedIndexChanged; the caller
        # invalidates stale source/target comparisons after a real selection change.
        $oldLoading=$window.Tag.Loading;$window.Tag.Loading=$true
        try {
            $camCombo.BeginUpdate()
            try {
                $camCombo.Items.Clear()
                foreach($cam in @(Get-TsmPocketSearchChoices $allCams $query)) { [void]$camCombo.Items.Add($cam) }
                $idx=Find-TsmPocketCamIndex $camCombo $preferred
                if($idx -ge 0){$camCombo.SelectedIndex=$idx}
                elseif($camCombo.Items.Count -eq 1 -or ($first -and $camCombo.Items.Count -gt 0)){$camCombo.SelectedIndex=0}
                else{$camCombo.SelectedIndex=-1}
            } finally {$camCombo.EndUpdate()}
        } finally {$window.Tag.Loading=$oldLoading}
    }
    $filterProjects={
        param($projectCombo,[string]$query)
        $selected=$projectCombo.SelectedItem
        $oldLoading=$window.Tag.Loading;$window.Tag.Loading=$true
        try {
            $projectCombo.BeginUpdate()
            try {
                $projectCombo.Items.Clear()
                foreach($project in @(Get-TsmPocketSearchChoices $choices $query)) {[void]$projectCombo.Items.Add($project)}
                $idx=-1
                if($null -ne $selected) {
                    for($i=0;$i -lt $projectCombo.Items.Count;$i++) {
                        if([string]::Equals([string]$projectCombo.Items[$i].ProjectKey,[string]$selected.ProjectKey,[StringComparison]::OrdinalIgnoreCase)){$idx=$i;break}
                    }
                }
                $projectCombo.SelectedIndex=$idx
            } finally {$projectCombo.EndUpdate()}
        } finally {$window.Tag.Loading=$oldLoading}
        # Filtering a selected project out is a real scope change: clear the
        # cached comparison and CAM selector, never retain an invisible source.
        if($null -ne $selected -and $null -eq $projectCombo.SelectedItem) {
            $camCombo=if([object]::ReferenceEquals($projectCombo,$sourceProject)){$sourceCombo}else{$targetCombo}
            $camCombo.Items.Clear()
            if([object]::ReferenceEquals($projectCombo,$sourceProject)){$window.Tag.SourceCams=@();$window.Tag.Source=$null}
            else{$window.Tag.TargetCams=@();$window.Tag.Target=$null}
            $window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
            $status.Text='Project filter changed the selection. Select a project, then its CAM.'
        }
    }
    $fillProjectCams={
        param($projectCombo,$camCombo,$preferred)
        $p=$projectCombo.SelectedItem
        if($null -eq $p){$camCombo.Items.Clear();return}
        Set-UiBusyMessage ('Searching CAMs in project '+[string]$p.Name)
        $rows=@(Get-TsmPocketProjectCams $p $window.Tag.ProjectCache)
        if([object]::ReferenceEquals($camCombo,$sourceCombo)) {
            $window.Tag.SourceCams=$rows
            & $filterCams $camCombo $rows $sourceCamFind.Text $preferred $true
        } else {
            $window.Tag.TargetCams=$rows
            & $filterCams $camCombo $rows $targetCamFind.Text $preferred $true
        }
        $status.Text=('{0}: {1} CAM(s) found; filter in Find CAM.' -f [string]$p.Name,$rows.Count)
    }
    $selectProject={
        param($projectCombo,$projectChoice)
        if($null -eq $projectChoice){return $false}
        for($i=0;$i -lt $projectCombo.Items.Count;$i++){
            if([string]::Equals([string]$projectCombo.Items[$i].ProjectKey,[string]$projectChoice.ProjectKey,[StringComparison]::OrdinalIgnoreCase)){
                $projectCombo.SelectedIndex=$i
                return $true
            }
        }
        return $false
    }
    $setDestinationToOpenCam={
        $current=Get-SelectedCamRow
        if($null -eq $current){throw 'Select a CAM in the main CAM tab first.'}
        $projectChoice=Find-TsmPocketProjectChoice $choices $current
        if($null -eq $projectChoice){throw 'Could not find the open CAM project in accessible PDM projects.'}
        $window.Tag.Loading=$true
        try{
            $targetProjectFind.Text='';& $filterProjects $targetProject ''
            $targetCamFind.Text=''
            [void](& $selectProject $targetProject $projectChoice)
            & $fillProjectCams $targetProject $targetCombo $current
            if((Find-TsmPocketCamIndex $targetCombo $current) -lt 0){throw 'The open CAM was not found in its project inventory.'}
        }finally{$window.Tag.Loading=$false}
        $window.Tag.Target=$null;$window.Tag.Rows=@();$grid.Rows.Clear();$window.Tag.Queued=@()
        $status.Text=('Destination: '+[string]$current.Name+' (project '+[string]$projectChoice.Name+').')
    }
    $refreshEditorUi={
        if($window.Tag.EditorSession){return}
        $btnEditMounted.Enabled=$false;$btnProbeEditor.Enabled=$false
        if($null -eq $grid.CurrentRow -or $null -eq $grid.CurrentRow.Tag){$editorHint.Text='Select a mounted destination tool to edit.';return}
        try{$null=Get-TsmEditorCandidate $window.Tag.Target $grid.CurrentRow.Tag;$btnEditMounted.Enabled=$true;$btnProbeEditor.Enabled=$true;$editorHint.Text='Manual editor experiment - no automatic writes or accept'}catch{$editorHint.Text=$_.Exception.Message}
    }
    $refreshQueueUi={
        $count=@($window.Tag.Queued).Count
        $queuedLabel.Text=('{0} queued | NOT applied to TopSolid' -f $count)
        $btnClear.Enabled=($count -gt 0);$btnPlan.Enabled=($count -gt 0)
        $btnApplyAdd.Enabled=$false
        if($count -eq 1 -and $window.Tag.SourceLive -and $null -ne $window.Tag.Source -and $null -ne $window.Tag.Target){
            try{$null=Get-TsmVerifiedAddCandidate $window.Tag.Source $window.Tag.Target $window.Tag.Rows ([string]$window.Tag.Queued[0]);$btnApplyAdd.Enabled=$true}catch{ $btnApplyAdd.Enabled=$false; $queuedLabel.Text=('Add blocked: '+$_.Exception.Message); Write-SilentCatch $_ }
        }
        $window.Tag.Rendering=$true
        try {
            foreach($r in $grid.Rows){
                $safe=($null -ne $r.Tag -and [bool]$r.Tag.Proposal)
                $r.Cells['Choose'].ReadOnly=(-not $safe)
                $key=if($safe){[string]$r.Tag.Slot}else{''}
                $r.Cells['Choose'].Value=($safe -and ($window.Tag.Picked.ContainsKey($key) -or ($key -in @($window.Tag.Queued))))
            }
        } finally {$window.Tag.Rendering=$false}
    }
    $grid.Add_SelectionChanged({if($window.Tag -and -not $window.Tag.Rendering){& $refreshEditorUi}})
    $resetQueue={
        $window.Tag.Queued=@()
        $window.Tag.Picked=@{}
        $btnOne.Enabled=$false;$btnSelected.Enabled=$false;$btnAll.Enabled=$false;$btnDiag.Enabled=$false
        & $refreshQueueUi
        & $refreshEditorUi
    }
    # Search is local and instant: never call the PDM project/CAM scanner
    # from a text-change event, and never alter the main CAM tab.
    $sourceProjectFind.Add_TextChanged({& $filterProjects $sourceProject $sourceProjectFind.Text})
    $targetProjectFind.Add_TextChanged({& $filterProjects $targetProject $targetProjectFind.Text})
    $sourceCamFind.Add_TextChanged({
        $old=$sourceCombo.SelectedItem
        & $filterCams $sourceCombo @($window.Tag.SourceCams) $sourceCamFind.Text $old $false
        if($null -ne $old -and ($null -eq $sourceCombo.SelectedItem -or -not (Test-SameCamRow $sourceCombo.SelectedItem $old))){
            $window.Tag.Source=$null;$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
        }
    })
    $targetCamFind.Add_TextChanged({
        $old=$targetCombo.SelectedItem
        & $filterCams $targetCombo @($window.Tag.TargetCams) $targetCamFind.Text $old $false
        if($null -ne $old -and ($null -eq $targetCombo.SelectedItem -or -not (Test-SameCamRow $targetCombo.SelectedItem $old))){
            $window.Tag.Target=$null;$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
        }
    })
    # Enter selects the first visible project if the filter narrowed the list;
    # this deliberately triggers the existing single-project lazy CAM scan.
    $sourceProjectFind.Add_KeyDown({param($sender,$e)
        if($e.KeyCode -eq [Windows.Forms.Keys]::Enter -and $sourceProject.Items.Count -gt 0){
            $sourceProject.SelectedIndex=0;$e.Handled=$true;$e.SuppressKeyPress=$true
        }
    })
    $targetProjectFind.Add_KeyDown({param($sender,$e)
        if($e.KeyCode -eq [Windows.Forms.Keys]::Enter -and $targetProject.Items.Count -gt 0){
            $targetProject.SelectedIndex=0;$e.Handled=$true;$e.SuppressKeyPress=$true
        }
    })
    $renderRows={
        [void]$grid.EndEdit()
        $window.Tag.Rendering=$true
        $grid.Rows.Clear()
        $visible=0;$safeVisible=0
        foreach($r in @($window.Tag.Rows | Sort-Object { Get-TsmPocketDisplaySortKey $_ })) {
            if(-not (Test-TsmPocketComparisonVisible $r $pocketSearch.Text $hideEmpty.Checked (-not $showVirtual.Checked) $false (-not $showMagazine.Checked) (-not $showTurret.Checked))){continue}
            $displaySlot=if([string]$r.DisplaySlot){[string]$r.DisplaySlot}else{[string]$r.Slot}
            $displayAction=if($r.Action -eq 'Match'){'Tool match'}else{$r.Action}
            $index=$grid.Rows.Add($false,$displaySlot,$r.SourceTool,$r.TargetTool,$displayAction,$r.Proposal,$r.Reason)
            $lineCount=[Math]::Max(([string]$r.SourceTool).Split([char]10).Count,([string]$r.TargetTool).Split([char]10).Count)
            if($lineCount -gt 1){$grid.Rows[$index].Height=[Math]::Min(180,(22*$lineCount+9))}
            $grid.Rows[$index].Tag=$r
            $grid.Rows[$index].Cells['Slot'].ToolTipText=([string]$r.Slot+' | '+[string]$r.Category)
            $grid.Rows[$index].Cells['Reason'].ToolTipText=[string]$r.Reason
            $grid.Rows[$index].Cells['Choose'].ReadOnly=(-not [bool]$r.Proposal)
            if([bool]$r.Proposal){$safeVisible++}
            $visible++
        }
        $allRows=@($window.Tag.Rows)
        $tCount=@($allRows | Where-Object {$_.IsTurret -and -not $_.IsVirtual}).Count
        $mCount=@($allRows | Where-Object {$_.Category -eq 'Magazine'}).Count
        $vCount=@($allRows | Where-Object {$_.IsVirtual}).Count
        $showTurret.Text=('Turret / spindle ({0})' -f $tCount)
        $showMagazine.Text=('Magazine ({0})' -f $mCount)
        $showVirtual.Text=('Virtual ({0})' -f $vCount)
        $visibleLabel.Text=('{0} / {1} shown' -f $visible,$allRows.Count)
        $target=$window.Tag.Target
        $queueAllowed=($null -ne $target)
        $btnOne.Enabled=($safeVisible -gt 0 -and $queueAllowed)
        $btnSelected.Enabled=($safeVisible -gt 0 -and $queueAllowed)
        $btnAll.Enabled=($safeVisible -gt 0 -and $queueAllowed)
        $window.Tag.Rendering=$false
        & $refreshQueueUi
        & $refreshEditorUi
    }
    # Checked selections survive changing a search filter; only currently
    # displayed rows are queued by Queue selected / Queue all visible.
    $grid.Add_CurrentCellDirtyStateChanged({
        if($grid.IsCurrentCellDirty -and $null -ne $grid.CurrentCell -and
           $grid.CurrentCell.ColumnIndex -eq $grid.Columns['Choose'].Index){
            [void]$grid.CommitEdit([Windows.Forms.DataGridViewDataErrorContexts]::Commit)
        }
    })
    $grid.Add_CellValueChanged({
        param($sender,$e)
        if($window.Tag.Rendering -or $e.RowIndex -lt 0 -or $e.ColumnIndex -ne $grid.Columns['Choose'].Index){return}
        $r=$grid.Rows[$e.RowIndex]
        if($null -eq $r.Tag -or -not [bool]$r.Tag.Proposal){return}
        $key=[string]$r.Tag.Slot
        if([bool]$r.Cells['Choose'].Value){$window.Tag.Picked[$key]=$true}
        elseif($window.Tag.Picked.ContainsKey($key)){$window.Tag.Picked.Remove($key)}
    })
    $pocketSearch.Add_TextChanged({& $renderRows})
    $hideEmpty.Add_CheckedChanged({& $renderRows})
    $showVirtual.Add_CheckedChanged({& $renderRows})
    $showTurret.Add_CheckedChanged({& $renderRows})
    $showMagazine.Add_CheckedChanged({& $renderRows})
    $window.Tag=$state
    $btnCompare.Add_Click({
        if($script:UiBusyActive){return}
        & $resetQueue
        Start-UiBusy 'Reading source and destination CAM pockets'
        try {
            $s=$window.Tag
            $src=$sourceCombo.SelectedItem;$dst=$targetCombo.SelectedItem
            if($null -eq $dst -or -not [string]$dst.PdmId){throw 'Choose a destination CAM with a verified PDM ID.'}
            if($s.SourceMode -eq 'Saved' -and [string]$s.Source.camPdmId -eq [string]$dst.PdmId){throw 'Saved master and destination refer to the same CAM.'}
            if($s.SourceMode -ne 'Saved'){
                if($null -eq $src -or (Test-SameCamRow $src $dst)){throw 'Choose two different CAMs, from any accessible projects.'}
                $s.Source=Get-TsmPocketLiveSetup $src;$s.SourceLive=$true
            }
            Set-UiBusyMessage ('Reading destination pocket inventory: '+[string]$dst.Name)
            $s.Target=Get-TsmPocketLiveSetup $dst
            Set-UiBusyMessage 'Comparing native pocket and PDM identities'
            $s.Rows=@(Compare-TsmPocketSetups $s.Source $s.Target)
            & $renderRows
            $btnDiag.Enabled=$true
            try{
                Assert-TsmNativeTransferCoverage $s.Source 'Master' 'Native transfer'
                Assert-TsmNativeTransferInventory $s.Target 'Destination' 'Native transfer'
                $pendingMaster=@(Get-TsmNativeTransferUnlocated $s.Source).Count
                $note.Text=if($pendingMaster){'Native transfer: '+$pendingMaster+' unresolved master tools; selected pockets checked individually.'}else{'Native copy / move TEST'}
            }catch{$note.Text=$_.Exception.Message;Write-Log $note.Text 'WARN'}
            $counts=@($s.Rows|Group-Object Action|ForEach-Object{$_.Name+' '+$_.Count}) -join ' | '
            $unlocated=@($s.Source.unlocatedTools | Where-Object { $null -ne $_ }).Count+@($s.Target.unlocatedTools | Where-Object { $null -ne $_ }).Count
            $coverage=if($unlocated -gt 0){' | '+$unlocated+' tool position(s) to verify'}else{''}
            if($s.Source.virtualInventoryStatus -eq 'Partial' -or $s.Target.virtualInventoryStatus -eq 'Partial'){$coverage+=' | Virtual inventory incomplete (see log)'}
            $status.Text='Master '+[string]$s.Source.project+' / '+$s.Source.cam+' -> destination '+[string]$s.Target.project+' / '+$s.Target.cam+' | '+$counts+$coverage+' (preview only)'
        }catch{
            $failure=$_.Exception.Message
            $window.Tag.Target=$null;$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
            $note.Text='Comparison failed - no valid destination snapshot'
            $status.Text='Comparison failed: '+$failure;[System.Windows.Forms.MessageBox]::Show($failure,'Tool Setup')|Out-Null
        }
        finally {Stop-UiBusy}
    })
    $btnDiag.Add_Click({
        try{
            $s=$window.Tag
            if(-not $btnDiag.Enabled -or $null -eq $s.Source -or $null -eq $s.Target -or @($s.Rows).Count -eq 0){throw 'Run Compare setups first.'}
            $diag=New-TsmPocketInventoryDiagnostic $s.Source $s.Target @($s.Rows)
            $dialog=New-Object System.Windows.Forms.SaveFileDialog
            $dialog.Title='Export both CAM pocket inventories (read-only)';$dialog.Filter='Inventory diagnostic (*.json)|*.json';$dialog.DefaultExt='json';$dialog.AddExtension=$true
            $dialog.FileName=('ToolSync-Inventory-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.json')
            try{
                if($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK){
                    [IO.File]::WriteAllText($dialog.FileName,(ConvertTo-Json -InputObject $diag -Depth 20),(New-Object Text.UTF8Encoding($false)))
                    $status.Text='Read-only inventory diagnostic exported: '+$dialog.FileName
                }
            }finally{$dialog.Dispose()}
        }catch{[System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Inventory diagnostic')|Out-Null}
    })
    $btnMountDiag.Add_Click({
        if($script:UiBusyActive){return}
        try{
            if($null -eq $targetCombo.SelectedItem){throw 'Select a destination CAM first.'}
            $dialog=New-Object System.Windows.Forms.SaveFileDialog
            $dialog.Title='Export live destination mounting diagnostic (read-only)';$dialog.Filter='Mounting diagnostic (*.json)|*.json';$dialog.DefaultExt='json';$dialog.AddExtension=$true
            $dialog.FileName=('ToolSync-Mounting-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.json')
            try{
                if($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){return}
                Start-UiBusy 'Reading destination mounting parameters and articulation evidence'
                try{
                    $diag=[ordered]@{schema='tsm-mounted-articulation-diagnostic-v1';version=$script:AppVersion;capturedUtc=[DateTime]::UtcNow.ToString('o');status='READ_ONLY_NOT_APPLIED';destination=(Get-TsmMountDiagnosticSnapshot $targetCombo.SelectedItem);apiSignatures=@(Get-TsmMountApiSignatures)}
                    [IO.File]::WriteAllText($dialog.FileName,(ConvertTo-Json -InputObject $diag -Depth 20),(New-Object Text.UTF8Encoding($false)))
                    $status.Text='Mounting diagnostic exported: '+$dialog.FileName
                }finally{Stop-UiBusy}
            }finally{$dialog.Dispose()}
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Mounting diagnostic')|Out-Null}
    })
    $btnLoad.Add_Click({
        try{
            $dlg=New-Object System.Windows.Forms.OpenFileDialog;$dlg.Filter='TopSolid pocket setup (*.json)|*.json'
            $folder=$script:TsmPocketSetupFolder
            if(Test-Path $folder){$dlg.InitialDirectory=$folder}
            if($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){return}
            $window.Tag.Source=Read-TsmPocketSetup $dlg.FileName
            $window.Tag.SourceLive=$false;$window.Tag.SourceMode='Saved';$window.Tag.SavedMaster=$dlg.FileName
            $sourceProject.Enabled=$false;$sourceCombo.Enabled=$false;$sourceProjectFind.Enabled=$false;$sourceCamFind.Enabled=$false;$btnLive.Enabled=$true
            $sourceHint.Text=('Saved master: '+[string]$window.Tag.Source.cam);$window.Tag.Rows=@();$grid.Rows.Clear()
            & $resetQueue
            $status.Text='Loaded saved setup '+$window.Tag.Source.cam+'; choose destination and Compare.'
        }catch{[System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Load pocket setup')|Out-Null}
    })
    $btnSave.Add_Click({
        if($script:UiBusyActive){return}
        Start-UiBusy 'Inspecting source CAM for pocket snapshot'
        try{
            $s=$window.Tag
            if($s.SourceMode -eq 'Saved'){throw 'Select Use live source to capture a new master CAM; loaded masters are already saved.'}
            if($null -eq $sourceCombo.SelectedItem){throw 'Select a master CAM first.'}
            $s.Source=Get-TsmPocketLiveSetup $sourceCombo.SelectedItem;$s.SourceLive=$true
        }catch{[System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Save pocket setup')|Out-Null;return}
        finally{Stop-UiBusy}
        try{
            $path=Save-TsmPocketSetup $s.Source
            if($path){$status.Text='Saved '+$path}
        }catch{[System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Save pocket setup')|Out-Null}
    })
    $btnOne.Add_Click({
        try {
            $current=$grid.CurrentRow
            if($null -eq $current -or $null -eq $current.Tag){throw 'Highlight a proposed change first.'}
            $key=[string]$current.Tag.Slot
            $plan=New-TsmPocketMasterDraft -Source $window.Tag.Source -Target $window.Tag.Target -Rows $window.Tag.Rows -SelectedSlots @($key)
            $window.Tag.Queued=@(@($window.Tag.Queued)+@($key)|Select-Object -Unique)
            & $refreshQueueUi
            $status.Text='Queued '+$key+' for review; no changes made.'
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Queue one')|Out-Null}
    })
    $btnSelected.Add_Click({
        try {
            [void]$grid.EndEdit()
            $keys=New-Object System.Collections.ArrayList
            # Checked boxes take precedence over row highlight (which can
            # remain on an unrelated/conflicting row after a previous click).
            foreach($r in $grid.Rows){
                if($null -ne $r.Tag -and [bool]$r.Tag.Proposal -and [bool]$r.Cells['Choose'].Value) {
                    [void]$keys.Add([string]$r.Tag.Slot)
                }
            }
            if($keys.Count -eq 0){
                foreach($r in $grid.SelectedRows){
                    if($null -ne $r.Tag -and [bool]$r.Tag.Proposal) {
                        [void]$keys.Add([string]$r.Tag.Slot)
                    }
                }
            }
            $keys=@($keys|Select-Object -Unique)
            $plan=New-TsmPocketMasterDraft -Source $window.Tag.Source -Target $window.Tag.Target -Rows $window.Tag.Rows -SelectedSlots $keys
            $window.Tag.Queued=@(@($window.Tag.Queued)+@($keys)|Select-Object -Unique)
            & $refreshQueueUi
            $status.Text=('{0} draft changes queued (not applied)' -f @($window.Tag.Queued).Count)
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Queue selected')|Out-Null}
    })
    $btnAll.Add_Click({
        try {
            # Queue all refers only to rows currently visible after searching/filtering.
            $keys=@($grid.Rows|Where-Object { $null -ne $_.Tag -and [bool]$_.Tag.Proposal }|
                ForEach-Object { [string]$_.Tag.Slot })
            $plan=New-TsmPocketMasterDraft -Source $window.Tag.Source -Target $window.Tag.Target -Rows $window.Tag.Rows -SelectedSlots $keys
            $window.Tag.Queued=@(@($window.Tag.Queued)+@($keys)|Select-Object -Unique)
            & $refreshQueueUi
            $status.Text=('{0} visible draft changes queued; hidden rows excluded' -f $keys.Count)
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Queue all')|Out-Null}
    })
    $btnClear.Add_Click({$window.Tag.Queued=@();$window.Tag.Picked=@{};& $refreshQueueUi;$status.Text='Transfer plan cleared; TopSolid unchanged.'})
    $setEditorLock={
        param([bool]$Locked)
        foreach($control in @($sourceBar,$targetBar,$actions,$filterBar,$grid,$transferBar)){$control.Enabled=(-not $Locked)}
        $btnNativeMove.Enabled=(-not $Locked);$btnNativeSource.Enabled=(-not $Locked);$btnNativeTarget.Enabled=(-not $Locked);$btnEditMounted.Enabled=(-not $Locked);$btnProbeEditor.Enabled=$true;$btnFinishEditor.Enabled=$Locked
    }
    $openNativeManager={
        param([bool]$Master)
        if($script:UiBusyActive -or $window.Tag.EditorSession){return}
        try{
            $cam=if($Master){$sourceCombo.SelectedItem}else{$targetCombo.SelectedItem}
            if($Master -and $window.Tag.SourceMode -eq 'Saved'){throw 'Choose a live master CAM to copy native tools.'}
            if($null -eq $cam){throw 'Select the corresponding CAM first.'}
            if($null -ne $sourceCombo.SelectedItem -and $null -ne $targetCombo.SelectedItem -and (Test-SameCamRow $sourceCombo.SelectedItem $targetCombo.SelectedItem)){throw 'Choose different master and destination CAMs.'}
            if(-not $Master){
                $msg='Open destination Tool Manager for '+[string]$cam.Name+'? Paste only into verified empty pockets. Choose Yes to preserve pocket assignment when TopSolid asks, and check the result before accepting. No keys are sent by this application.'
                if([Windows.Forms.MessageBox]::Show($msg,'Native copy/paste',[Windows.Forms.MessageBoxButtons]::OKCancel,[Windows.Forms.MessageBoxIcon]::Information) -ne [Windows.Forms.DialogResult]::OK){return}
            }
            # Native editing may invalidate any previous plan. Clear it even on a failed handoff.
            $window.Tag.Target=$null;$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
            $status.Text=if($Master){'Select mounted tools in master Tool Manager, Ctrl+C, close it without changes. Then open destination Tool Manager.'}else{'Paste in destination Tool Manager, confirm correct pockets, accept there and Compare setups again.'}
            Open-TsmNativeToolManager $cam
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Native Tool Manager')|Out-Null}
    }
    $btnAbortNative.Add_Click({
        if([string]$script:Application.ActiveCommandFullName){[Windows.Forms.MessageBox]::Show('Close the native manager first.','Native copy')|Out-Null;return}
        $window.Tag.NativeCopySession=$null;$btnAbortNative.Enabled=$false;$btnNativeCopy.Text='Copy selected (TEST)';& $setEditorLock $false
        $window.Tag.Target=$null;$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
        $status.Text='Copy session ended; no automatic undo. Inspect destination and compare again.'
    })
    $btnNativeMove.Add_Click({
        if($script:UiBusyActive -or $window.Tag.EditorSession -or $window.Tag.NativeCopySession){return}
        try{
            $s=$window.Tag
            if(-not $s.SourceLive -or $null -eq $s.Source -or $null -eq $s.Target -or -not $grid.CurrentRow -or -not $grid.CurrentRow.Tag){throw 'Compare two live CAMs and highlight one proposed Move.'}
            $slot=[string]$grid.CurrentRow.Tag.Slot
            $c=Get-TsmVerifiedMoveCandidate $s.Source $s.Target $s.Rows $slot
            $msg=('Move '+$c.Tool.toolName+' in '+$s.Target.cam+' from '+$c.OldPocket.pocket+' to '+$c.TargetPocket.pocket+"?`r`nUse a disposable CAM copy. No replacement or automatic save.")
            if([Windows.Forms.MessageBox]::Show($msg,'Confirm one native Move',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning,[Windows.Forms.MessageBoxDefaultButton]::Button2) -ne [Windows.Forms.DialogResult]::Yes){return}
            Start-UiBusy 'Verifying and moving one mounted occurrence'
            try{$result=Invoke-TsmVerifiedSingleMove $sourceCombo.SelectedItem $targetCombo.SelectedItem $s.Source $s.Target $slot;$status.Text=$result;[Windows.Forms.MessageBox]::Show($result,'Native Move')|Out-Null}finally{Stop-UiBusy;$s.Target=$null;$s.Rows=@();$grid.Rows.Clear();& $resetQueue}
        }catch{$status.Text='Move stopped: '+$_.Exception.Message;[Windows.Forms.MessageBox]::Show($status.Text,'Native Move')|Out-Null}
    })
    $btnNativeCopy.Add_Click({
        if($script:UiBusyActive -or $window.Tag.EditorSession){return}
        $s=$window.Tag
        $nativeAttempted=$false
        try{
            if($s.NativeCopySession){
                $session=$s.NativeCopySession
                if($session.Phase -eq 'Copied'){
                    $nativeAttempted=$true
                    Invoke-TsmNativePasteStage $session $sourceCombo.SelectedItem $targetCombo.SelectedItem
                    $btnNativeCopy.Text='Verify native copy';$status.Text='Choose Yes to preserve pockets, inspect and accept the native manager, then Verify native copy.'
                }else{
                    $result=Test-TsmNativePasteResult $session $sourceCombo.SelectedItem $targetCombo.SelectedItem
                    $s.NativeCopySession=$null;$btnAbortNative.Enabled=$false;$btnNativeCopy.Text='Copy selected (TEST)';& $setEditorLock $false
                    $s.Target=$null;$s.Rows=@();$grid.Rows.Clear();& $resetQueue;$status.Text=$result
                    [Windows.Forms.MessageBox]::Show($result,'Native copy')|Out-Null
                }
                return
            }
            if(-not $s.SourceLive -or $null -eq $s.Source -or $null -eq $s.Target){throw 'Compare two live CAMs first.'}
            [void]$grid.EndEdit()
            $keys=@($s.Queued)
            if(-not $keys.Count){$keys=@($grid.Rows|Where-Object {$_.Tag -and $_.Cells['Choose'].Value}|ForEach-Object {[string]$_.Tag.Slot})}
            if(-not $keys.Count -and $grid.CurrentRow -and $grid.CurrentRow.Tag){$keys=@([string]$grid.CurrentRow.Tag.Slot)}
            $c=@(Get-TsmNativeCopyCandidates $s.Source $s.Target $s.Rows $keys)
            $msg=('Copy '+$c.Count+' mounted tool(s) from '+$s.Source.cam+' to empty pockets in '+$s.Target.cam+"?`r`nUse a disposable destination CAM. Native confirmation and acceptance remain manual. Clipboard will be replaced; no automatic save.")
            if([Windows.Forms.MessageBox]::Show($msg,'Native copy experiment',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning,[Windows.Forms.MessageBoxDefaultButton]::Button2) -ne [Windows.Forms.DialogResult]::Yes){return}
            $nativeAttempted=$true
            $s.NativeCopySession=Invoke-TsmNativeCopyStage $sourceCombo.SelectedItem $targetCombo.SelectedItem $s.Source $s.Target $keys
            & $setEditorLock $true;$btnProbeEditor.Enabled=$false;$btnFinishEditor.Enabled=$false
            $btnAbortNative.Enabled=$true;$btnNativeCopy.Text='Paste copied tools';$status.Text='Tools selected and copied. Close master Tool Manager without changes, then click Paste copied tools.'
        }catch{
            $status.Text='Native copy stopped: '+$_.Exception.Message
            if($s.NativeCopySession -and $s.NativeCopySession.Phase -eq 'Paste requested'){$btnNativeCopy.Text='Verify native copy'}
            [Windows.Forms.MessageBox]::Show($status.Text,'Native copy')|Out-Null
            # Retain a pending paste only to allow inspection/verification after the native command ends.
            if(($nativeAttempted -or $s.NativeCopySession) -and (-not $s.NativeCopySession -or -not [string]$script:Application.ActiveCommandFullName)){$s.NativeCopySession=$null;$btnAbortNative.Enabled=$false;$btnNativeCopy.Text='Copy selected (TEST)';& $setEditorLock $false;$s.Target=$null;$s.Rows=@();$grid.Rows.Clear();& $resetQueue}
        }
    })
    $btnNativeSource.Add_Click({& $openNativeManager $true})
    $btnNativeTarget.Add_Click({& $openNativeManager $false})
    $btnEditMounted.Add_Click({
        if($script:UiBusyActive -or $window.Tag.EditorSession){return}
        try{
            if($null -eq $grid.CurrentRow -or $null -eq $grid.CurrentRow.Tag){throw 'Compare setups and select one destination tool row.'}
            $row=$grid.CurrentRow.Tag
            $session=Get-TsmEditorPreflight $targetCombo.SelectedItem $window.Tag.Target $row
            $msg=('Open native editor for '+$session.CamName+' / '+$(if($session.Expected.logicalPosition){$session.Expected.logicalPosition}else{$session.Expected.PhysicalPocket.pocket})+' / '+$session.Expected.toolName+"?`r`nUse a disposable CAM copy. You must check the tool name in TopSolid and accept or cancel manually. No automatic parameter write or save.`r`nMaster measured stick-out: "+$session.Desired.stickoutMm+' mm (NOT necessarily the slider distance); indexing: '+$session.Desired.indexationDeg+' deg.')
            if([Windows.Forms.MessageBox]::Show($msg,'Confirm editor experiment',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning,[Windows.Forms.MessageBoxDefaultButton]::Button2) -ne [Windows.Forms.DialogResult]::Yes){return}
            # Revalidate after confirmation; do not activate a document or select by name.
            $session=Get-TsmEditorPreflight $targetCombo.SelectedItem $window.Tag.Target $row
            $window.Tag.EditorSession=$session;& $setEditorLock $true
            $command='TopSolid.Cam.NC.Kernel.UI.Tools.Commands.ToolEditionCommand'
            if(-not $script:Application.InvokeCommand($command)){
                if(-not [string]$script:Application.ActiveCommandFullName){$window.Tag.EditorSession=$null;& $setEditorLock $false;& $refreshQueueUi}
                throw 'TopSolid reports the command was not invoked. If no editor is active, open it manually and use Export editor controls.'
            }
            $active=[string]$script:Application.ActiveCommandFullName
            $editorHint.Text=if($active -ceq $command){'Editor active. Export editor controls before accepting.'}else{'Invocation returned true; active command not confirmed. Inspect TopSolid; no automatic edit.'}
            $status.Text='Editor experiment in progress. Do not edit the master or other tools.'
            try{$script:Application.BringToFrontWindow()}catch{Write-SilentCatch $_}
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Mounted tool editor')|Out-Null}
    })
    $btnProbeEditor.Add_Click({
        $session=$window.Tag.EditorSession
        try{
            $command='TopSolid.Cam.NC.Kernel.UI.Tools.Commands.ToolEditionCommand'
            $manualProbe=($null -eq $session)
            if($manualProbe){
                if($null -eq $grid.CurrentRow -or $null -eq $grid.CurrentRow.Tag){throw 'Compare setups and select the intended destination row before manually opening the native editor.'}
                $row=$grid.CurrentRow.Tag;$target=$window.Tag.Target
                $expected=Get-TsmEditorCandidate $target $row
                $null=Get-TsmEditorLiveDocument $targetCombo.SelectedItem $target.camPdmId
                $session=[pscustomobject]@{CamPdmId=$target.camPdmId;CamName=$target.cam;Expected=$expected;Before=$expected;Operation=$null;ProcessId=[int]$script:Application.ProcessId;Desired=[pscustomobject]@{stickoutMm=$row.SourceStickoutMm;indexationDeg=$row.SourceIndexationDeg;orientationDeg=$row.SourceOrientationDeg;inclinationDeg=$row.SourceInclinationDeg}}
            }
            if([string]$script:Application.ActiveCommandFullName -cne $command -or [int]$script:Application.ProcessId -ne $session.ProcessId){throw 'The expected native editor is not active in the connected TopSolid process.'}
            $null=Get-TsmEditorLiveDocument $targetCombo.SelectedItem $session.CamPdmId
            if($manualProbe){$window.Tag.EditorSession=$session;& $setEditorLock $true;$editorHint.Text='Manual editor probe - confirm actual target; finish after closing.'}
            $ui=Get-TsmEditorUiEvidence $session.ProcessId
            $diag=[pscustomobject]@{schema='tsm-mounted-editor-uia-v2';version=$script:AppVersion;capturedUtc=[DateTime]::UtcNow.ToString('o');status='READ_ONLY_UI_PROBE';targetBinding=if($manualProbe){'Manual editor: selected row is intended target only; actual dialog target not verified'}else{'Command launched with verified preselection; actual dialog target still requires operator confirmation'};cam=$session.CamName;camPdmId=$session.CamPdmId;position=if($session.Expected.logicalPosition){$session.Expected.logicalPosition}else{$session.Expected.PhysicalPocket.pocket};nativeToolKey=$session.Expected.nativeToolKey;operationKey=(Get-CamElementCacheKey $session.Operation);command=$command;before=$session.Before;beforeOrigin=if($manualProbe){'previous comparison, not live pre-edit readback'}else{'live preflight'};desired=$session.Desired;uia=$ui}
            $dlg=New-Object Windows.Forms.SaveFileDialog;$dlg.Filter='JSON diagnostic (*.json)|*.json';$dlg.FileName=('ToolSync-Editor-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.json')
            try{if($dlg.ShowDialog() -eq [Windows.Forms.DialogResult]::OK){[IO.File]::WriteAllText($dlg.FileName,($diag|ConvertTo-Json -Depth 15),[Text.UTF8Encoding]::new($false));$status.Text=('UI probe saved: '+$ui.dialogCount+' editor dialogs; '+$ui.rawTree.Count+' scoped elements. No values changed.')}}finally{$dlg.Dispose()}
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Editor control probe')|Out-Null}
    })
    $btnFinishEditor.Add_Click({
        $session=$window.Tag.EditorSession
        if($null -eq $session){return}
        try{
            if([string]$script:Application.ActiveCommandFullName){throw 'Accept or cancel the TopSolid dialog and finish the active command first.'}
            $doc=Get-TsmEditorLiveDocument $targetCombo.SelectedItem $session.CamPdmId
            try{
                $actual=Get-TsmEditorLiveOccurrence $doc $session.Expected $false
                $e=$actual.Evidence;$d=$session.Desired
                $same=(Test-TsmAddStickoutMatches $e.stickoutMm $d.stickoutMm)
                foreach($f in @('indexationDeg','orientationDeg','inclinationDeg')){if(-not (Test-TsmMountAngleMatches $e.$f $d.$f)){$same=$false}}
                $result=('Before / after / master: stick-out '+$session.Before.stickoutMm+' / '+$e.stickoutMm+' / '+$d.stickoutMm+' mm; indexation '+$session.Before.indexationDeg+' / '+$e.indexationDeg+' / '+$d.indexationDeg+' deg.')
                if($same){$result+=' Measured mounting fields match; full setup, offsets and toolpaths NOT certified.'}else{$result+=' Measured fields differ or are unknown. Review manually.'}
            }catch{$result='Editor closed but readback could not be verified: '+$_.Exception.Message}
            $window.Tag.EditorSession=$null;& $setEditorLock $false
            $window.Tag.Target=$null;$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
            $editorHint.Text='Manual editor experiment - recompare before further actions.';$status.Text=$result
            [Windows.Forms.MessageBox]::Show($result,'Mounted tool readback')|Out-Null
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Finish editor')|Out-Null}
    })
    $window.Add_FormClosing({param($sender,$e)
        if($window.Tag.NativeCopySession){$e.Cancel=$true;[Windows.Forms.MessageBox]::Show('Finish or cancel native transfer and verify before closing.','Native copy active')|Out-Null;return}
        if($window.Tag.EditorSession){$e.Cancel=$true;[Windows.Forms.MessageBox]::Show('Finish or cancel the TopSolid editor, then click Finish / verify edit.','Editor experiment active')|Out-Null}
    })
    $btnApplyAdd.Add_Click({
        if($script:UiBusyActive -or -not $btnApplyAdd.Enabled){return}
        try{
            $s=$window.Tag;$slot=[string]$s.Queued[0]
            $candidate=Get-TsmVerifiedAddCandidate $s.Source $s.Target $s.Rows $slot
            $msg='TEST: Library Add (not native copy; articulation displacement is not verified): '+$candidate.TargetPocket.pocket+' '+$candidate.Tool.toolName+' to '+$s.Target.cam+"?`r`nUse a disposable CAM copy. Master and operation links must remain unchanged. No automatic save."
            if([Windows.Forms.MessageBox]::Show($msg,'Confirm one CAM tool addition',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning,[Windows.Forms.MessageBoxDefaultButton]::Button2) -ne [Windows.Forms.DialogResult]::Yes){return}
            Start-UiBusy 'Rechecking live source and destination; adding one tool'
            try{
                $result=Invoke-TsmVerifiedSingleAdd $sourceCombo.SelectedItem $targetCombo.SelectedItem $s.Source $s.Target $slot
                $s.Target=$null;$s.Rows=@();$grid.Rows.Clear();& $resetQueue
                $status.Text=$result;$note.Text='Recompare before any further changes'
                [Windows.Forms.MessageBox]::Show($result,'Tool Sync Add')|Out-Null
            }finally{Stop-UiBusy}
        }catch{
            $window.Tag.Target=$null;$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
            $status.Text='Add blocked/failed; compare again. '+$_.Exception.Message
            [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Tool Sync Add')|Out-Null
        }
    })
    $btnPlan.Add_Click({
        try {
            $plan=New-TsmPocketMasterDraft -Source $window.Tag.Source -Target $window.Tag.Target -Rows $window.Tag.Rows -SelectedSlots @($window.Tag.Queued)
            $path=Save-TsmPocketTransferPlan $plan
            if($path){$status.Text=('Saved preview transfer plan: '+$path+' | NOT APPLIED')}
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Save transfer plan')|Out-Null}
    })
    $sourceProject.Add_SelectedIndexChanged({
        if($window.Tag.Loading){return}
        $window.Tag.Loading=$true
        Start-UiBusy 'Finding master/source CAM documents'
        try{
            $sourceCamFind.Text=''
            & $fillProjectCams $sourceProject $sourceCombo $null
            $window.Tag.Source=$null;$window.Tag.SourceMode='Live';$window.Tag.SourceLive=$true
            $btnLive.Enabled=$false;$sourceProject.Enabled=$true;$sourceCombo.Enabled=$true
            $window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
        }catch{$status.Text='Source project lookup failed: '+$_.Exception.Message}
        finally{Stop-UiBusy;$window.Tag.Loading=$false}
    })
    $targetProject.Add_SelectedIndexChanged({
        if($window.Tag.Loading){return}
        $window.Tag.Loading=$true
        Start-UiBusy 'Finding destination CAM documents'
        try{
            $targetCamFind.Text=''
            & $fillProjectCams $targetProject $targetCombo $null
            $window.Tag.Target=$null;$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
        }catch{$status.Text='Destination project lookup failed: '+$_.Exception.Message}
        finally{Stop-UiBusy;$window.Tag.Loading=$false}
    })
    $sourceCombo.Add_SelectedIndexChanged({
        if($window.Tag.Loading){return}
        $window.Tag.Source=$null;$window.Tag.SourceLive=$true;$window.Tag.SourceMode='Live'
        $window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
        $status.Text='Master CAM changed; compare again.'
    })
    $targetCombo.Add_SelectedIndexChanged({
        if($window.Tag.Loading){return}
        $window.Tag.Target=$null;$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
        $status.Text='Destination CAM changed; compare again.'
    })
    $btnUseCurrent.Add_Click({
        if($script:UiBusyActive){return}
        Start-UiBusy 'Finding open CAM project'
        try{& $setDestinationToOpenCam;& $resetQueue}
        catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Use CAM tab selection')|Out-Null}
        finally{Stop-UiBusy}
    })
    $btnSwap.Add_Click({
        if($script:UiBusyActive){return}
        if($window.Tag.SourceMode -eq 'Saved'){
            [Windows.Forms.MessageBox]::Show('Saved masters can only be sources. Choose Use live source before reversing.','Reverse direction')|Out-Null
            return
        }
        $oldSource=$sourceCombo.SelectedItem;$oldTarget=$targetCombo.SelectedItem
        $oldSourceProject=$sourceProject.SelectedItem;$oldTargetProject=$targetProject.SelectedItem
        if($null -eq $oldSource -or $null -eq $oldTarget){return}
        $window.Tag.Loading=$true
        try{
            $sourceProjectFind.Text='';& $filterProjects $sourceProject ''
            $targetProjectFind.Text='';& $filterProjects $targetProject ''
            $sourceCamFind.Text='';$targetCamFind.Text=''
            [void](& $selectProject $sourceProject $oldTargetProject)
            & $fillProjectCams $sourceProject $sourceCombo $oldTarget
            [void](& $selectProject $targetProject $oldSourceProject)
            & $fillProjectCams $targetProject $targetCombo $oldSource
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Reverse direction')|Out-Null}
        finally{$window.Tag.Loading=$false}
        $window.Tag.Source=$null;$window.Tag.Target=$null;$window.Tag.SourceLive=$true
        $window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
        $status.Text='Direction reversed; compare again. No pocket changes.'
    })
    $btnLive.Add_Click({
        $window.Tag.Source=$null;$window.Tag.SourceMode='Live';$window.Tag.SourceLive=$true;$window.Tag.SavedMaster=''
        $sourceProject.Enabled=$true;$sourceCombo.Enabled=$true;$sourceProjectFind.Enabled=$true;$sourceCamFind.Enabled=$true;$btnLive.Enabled=$false
        $window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
        $sourceHint.Text='Project / CAM';$status.Text='Live master CAM restored; compare again.'
    })
    $btnRefresh.Add_Click({
        if($script:UiBusyActive){return}
        $window.Tag.ProjectCache=@{}
        $window.Tag.Loading=$true
        Start-UiBusy 'Refreshing independent project CAM inventories'
        try{
            $oldSrc=$sourceCombo.SelectedItem;$oldDst=$targetCombo.SelectedItem
            & $fillProjectCams $sourceProject $sourceCombo $oldSrc
            & $fillProjectCams $targetProject $targetCombo $oldDst
            $window.Tag.Source=$null;$window.Tag.Target=$null
            $window.Tag.SourceMode='Live';$window.Tag.SourceLive=$true
            $sourceProject.Enabled=$true;$sourceCombo.Enabled=$true;$sourceProjectFind.Enabled=$true;$sourceCamFind.Enabled=$true;$btnLive.Enabled=$false
            $sourceHint.Text='Project / CAM';$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue
        }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Refresh CAMs')|Out-Null}
        finally{Stop-UiBusy;$window.Tag.Loading=$false}
    })
    # Prefer the CAM selected in the main tab as destination. Users may
    # freely choose another project as master or reverse both sides.
    $currentCam=Get-SelectedCamRow
    $currentProject=Find-TsmPocketProjectChoice $choices $currentCam
    if($null -eq $currentProject){$currentProject=$choices[0]}
    $window.Tag.Loading=$true
    Start-UiBusy 'Loading available master and destination CAMs'
    try{
        [void](& $selectProject $targetProject $currentProject)
        & $fillProjectCams $targetProject $targetCombo $currentCam
        [void](& $selectProject $sourceProject $currentProject)
        & $fillProjectCams $sourceProject $sourceCombo $null
        if($sourceCombo.Items.Count -gt 1 -and $null -ne $targetCombo.SelectedItem -and
           (Test-SameCamRow $sourceCombo.SelectedItem $targetCombo.SelectedItem)){
            for($ix=0;$ix -lt $sourceCombo.Items.Count;$ix++){
                if(-not (Test-SameCamRow $sourceCombo.Items[$ix] $targetCombo.SelectedItem)){$sourceCombo.SelectedIndex=$ix;break}
            }
        }
    }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Load Tool Setup projects')|Out-Null}
    finally{Stop-UiBusy;$window.Tag.Loading=$false}
    [void]$window.ShowDialog()
    $window.Dispose()
}
