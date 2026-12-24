# Read-only standalone diagnostic. Never loads the main application or invokes its write paths.
function Get-TsmDraftInterface([string]$name){
    $t=$script:DAType[$name];if(-not $t){throw "Required interface missing: $name"};return $t
}
function Get-TsmDraftMethod($type,[string]$name,[string[]]$inputs,[switch]$Outputs){
    $matches=@($type.GetMethods()|Where-Object {
        if($_.Name -cne $name){return $false}
        $p=@($_.GetParameters());if($p.Count -lt $inputs.Count){return $false}
        for($i=0;$i -lt $inputs.Count;$i++){if($p[$i].ParameterType.Name -cne $inputs[$i] -or $p[$i].ParameterType.IsByRef){return $false}}
        if(-not $Outputs){return $p.Count -eq $inputs.Count}
        if($p.Count -eq $inputs.Count -or $_.ReturnType -ne [void]){return $false}
        for($i=$inputs.Count;$i -lt $p.Count;$i++){if(-not $p[$i].IsOut -or -not $p[$i].ParameterType.IsByRef){return $false}}
        return $true
    })
    if($matches.Count -ne 1){throw "Unverified or ambiguous signature: $($type.FullName).$name ($($inputs -join ','))"}
    return $matches[0]
}
$script:DAConnected=$false;$script:DADraftingConnected=$false
# Close this process's automation channels before PowerShell exits. Without it TopSolid
# logs a burst of CommunicationException (pipe 109) for every read.
function Disconnect-TsmDraftHost {
    if($script:DADraftingConnected){try{[TopSolid.Cad.Drafting.Automating.TopSolidDraftingHost]::Disconnect()}catch{Write-Verbose $_.Exception.Message};$script:DADraftingConnected=$false}
    if($script:DAConnected){try{[TopSolid.Kernel.Automating.TopSolidHost]::Disconnect()}catch{Write-Verbose $_.Exception.Message};$script:DAConnected=$false}
}
function Assert-TsmDraftIdle {
    if([string]$script:DAApplication.ActiveCommandFullName){throw 'Active TopSolid command: finish or cancel it before reading.'}
}
function Write-TsmDraftStage([string]$message){
    Write-Host $message
    if(Get-Command Set-UiBusyMessage -CommandType Function -ErrorAction SilentlyContinue){Set-UiBusyMessage $message}
}
function Invoke-TsmDraftGetter($method,$service,[object[]]$arguments){
    Assert-TsmDraftIdle
    # Reflection does not automatically unwrap PSObject values emitted by pipelines.
    # Normalize only by-value input arguments, preserving the original array and
    # its by-ref output slots for callers that read them after Invoke.
    $parameters=$method.GetParameters()
    if($parameters.Length -ne $arguments.Length){throw "Reflection argument count mismatch: $($method.Name)"}
    for($i=0;$i -lt $parameters.Length;$i++){
        if($parameters[$i].ParameterType.IsByRef -or $null -eq $arguments[$i]){continue}
        $arguments[$i]=$arguments[$i].PSObject.BaseObject
    }
    return ,($method.Invoke($service,$arguments))
}
function Convert-TsmDraftRaw($value){
    if($null -eq $value){return $null}
    if($value -is [string] -or $value -is [bool] -or $value -is [ValueType]){
        if($value.GetType().IsPrimitive -or $value -is [decimal] -or $value -is [string]){return $value}
        if($value.GetType().IsEnum){return [string]$value}
        if($value.PSObject.Properties['X'] -and $value.PSObject.Properties['Y']){return [ordered]@{x=$value.X;y=$value.Y}}
        if($value.PSObject.Properties['Id']){return [ordered]@{id=[string]$value.Id;text=[string]$value}}
        return [string]$value
    }
    if($value -is [Collections.IEnumerable]){return ,@($value|ForEach-Object {Convert-TsmDraftRaw $_})}
    return [string]$value
}
function Read-TsmDraftOut($method,$service,$element){
    $p=@($method.GetParameters());$args2=New-Object 'object[]' $p.Count;$args2[0]=$element
    for($i=1;$i -lt $p.Count;$i++){
        $t=$p[$i].ParameterType.GetElementType()
        if($t.IsValueType){$args2[$i]=[Activator]::CreateInstance($t)}
    }
    [void](Invoke-TsmDraftGetter $method $service $args2)
    $result=[ordered]@{};for($i=1;$i -lt $p.Count;$i++){$result[$p[$i].Name]=Convert-TsmDraftRaw $args2[$i]}
    return $result
}
# Keep native IDs in memory: never resolve a drawing from its displayed name alone.
function Get-TsmDraftCandidates($Open,$Docs,$IsDraft,$Draftings,$Name){
    foreach($d in (Invoke-TsmDraftGetter $Open $Docs @())){
        if(-not (Invoke-TsmDraftGetter $IsDraft $Draftings @($d))){continue}
        # DocumentId is not ElementId. TopSolid 7.20 DocumentId exposes
        # PdmDocumentId, not Id. Keep the actual DocumentId for equality checks.
        if(-not $d.PSObject.Properties['PdmDocumentId']){throw 'DocumentId.PdmDocumentId indisponible dans cette version de TopSolid.'}
        $revision=[string]$d.PdmDocumentId
        if([string]::IsNullOrWhiteSpace($revision)){throw 'Identifiant PDM du plan indisponible. Enregistrer le plan puis relancer la lecture.'}
        [pscustomobject]@{document=$d;native_id=$revision;revision=$revision;name=[string](Invoke-TsmDraftGetter $Name $Docs @($d))}
    }
}
function Show-TsmDraftPicker([object[]]$Candidates){
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $form=New-Object Windows.Forms.Form
    try{
        $form.Text='Contrôle cotes - Choisir un plan TopSolid'
        $form.StartPosition='CenterScreen';$form.TopMost=$true
        $form.ClientSize=New-Object Drawing.Size(800,390)
        $form.MinimumSize=New-Object Drawing.Size(520,260)
        $form.AutoScaleMode='Dpi'
        $layout=New-Object Windows.Forms.TableLayoutPanel
        $layout.Dock='Fill';$layout.ColumnCount=1;$layout.RowCount=3
        $layout.Padding=New-Object Windows.Forms.Padding(10)
        [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,52)))
        [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))
        [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,48)))
        $form.Controls.Add($layout)
        $label=New-Object Windows.Forms.Label
        $label.Text=('{0} plans ouverts. Sélectionner le plan à lire. Aucun autre plan ne sera modifié ou fermé.' -f $Candidates.Count)
        $label.Dock='Fill';$layout.Controls.Add($label,0,0)
        $list=New-Object Windows.Forms.ListBox
        $list.Dock='Fill';$list.HorizontalScrollbar=$true;$list.IntegralHeight=$false
        for($i=0;$i -lt $Candidates.Count;$i++){
            $c=$Candidates[$i]
            [void]$list.Items.Add(('{0}. {1} | ID PDM : {2}' -f ($i+1),$c.name,$c.native_id))
        }
        $layout.Controls.Add($list,0,1)
        $bar=New-Object Windows.Forms.FlowLayoutPanel
        $bar.Dock='Fill';$bar.FlowDirection='RightToLeft';$bar.WrapContents=$false
        $ok=New-Object Windows.Forms.Button
        $ok.Text='Lire ce plan';$ok.AutoSize=$true;$ok.Enabled=$false;$ok.DialogResult=[Windows.Forms.DialogResult]::OK
        $cancel=New-Object Windows.Forms.Button
        $cancel.Text='Annuler';$cancel.AutoSize=$true;$cancel.DialogResult=[Windows.Forms.DialogResult]::Cancel
        $bar.Controls.Add($ok);$bar.Controls.Add($cancel);$layout.Controls.Add($bar,0,2)
        $form.AcceptButton=$ok;$form.CancelButton=$cancel
        $list.Tag=$ok
        $list.Add_SelectedIndexChanged({param($sender,$eventArgs) $sender.Tag.Enabled=($sender.SelectedIndex -ge 0)})
        $list.SelectedIndex=-1
        if($form.ShowDialog() -eq [Windows.Forms.DialogResult]::OK -and $list.SelectedIndex -ge 0){return $list.SelectedIndex}
        return -1
    }finally{$form.Dispose()}
}
function Select-TsmDraftCandidate {
    param([object[]]$Candidates,[switch]$AllowPicker,[scriptblock]$Picker={param($choices) Show-TsmDraftPicker $choices})
    if($Candidates.Count -eq 0){throw 'Aucun plan TopSolid ouvert. Ouvrir un plan puis réessayer.'}
    if($Candidates.Count -eq 1){return $Candidates[0]}
    if(-not $AllowPicker){throw 'Plusieurs plans ouverts. Relancer avec -SelectDrawing pour choisir le plan.'}
    $index=& $Picker $Candidates
    if($index -isnot [int]){throw 'Sélection de plan invalide.'}
    if($index -eq -1){return $null}
    if($index -lt 0 -or $index -ge $Candidates.Count){throw 'Sélection de plan invalide.'}
    return $Candidates[$index]
}
function Confirm-TsmDraftCandidate($Selected,[object[]]$Current){
    # Do not use the PDM text or displayed name as the identity of an open
    # document. Native DocumentId.Equals distinguishes open document handles.
    $matches=@($Current|Where-Object {
        $null -ne $_.document -and $null -ne $Selected.document -and
        [object]::Equals($_.document,$Selected.document) -and
        $_.revision -ceq $Selected.revision -and $_.name -ceq $Selected.name
    })
    if($matches.Count -ne 1){throw 'Le plan choisi a été fermé, renommé ou remplacé. Relancer la lecture.'}
    return $matches[0]
}

# Only inspect property names advertised by IElements; no private DB access.
# These are raw diagnostics, never interpreted as actual tolerances by the converter.
function Read-TsmDraftPropertyEvidence($methods,$service,$element,[switch]$AllProperties){
    $result=[ordered]@{names=@();values=@();warnings=@()}
    if(-not $methods.ContainsKey('GetProperties')){return $result}
    try{
        $result.names=@(foreach($property in (Invoke-TsmDraftGetter $methods['GetProperties'] $service @($element))){[string]$property})
        if(-not $methods.ContainsKey('GetPropertyType')){return $result}
        $keys=if($AllProperties){@($result.names|Select-Object -First 100)}else{@($result.names | Where-Object {$_ -match 'toler|deviation|fit|ajust|nominal|precision|upper|lower|zone|page|sheet|chamfer|chanfrein|angle|radius|radial|rayon|diameter|diametre|dimension|cote|valeur'} | Select-Object -First 20)}
        if($AllProperties -and $result.names.Count -gt 100){$result.warnings+=@('Property read limit: 100; full names retained.')}
        foreach($key in $keys){
            $entry=[ordered]@{name=$key;type=$null;value=$null;unit=$null;status='type-only'}
            $result.values+=@($entry)
            try{
                $entry.type=[string](Invoke-TsmDraftGetter $methods['GetPropertyType'] $service @($element,$key))
                $getter=switch -CaseSensitive ($entry.type){'Real' {'GetPropertyRealValue'} 'Text' {'GetPropertyTextValue'} 'Integer' {'GetPropertyIntegerValue'} 'Boolean' {'GetPropertyBooleanValue'} default {''}}
                if($getter -and $methods.ContainsKey($getter)){
                    $entry.value=Convert-TsmDraftRaw (Invoke-TsmDraftGetter $methods[$getter] $service @($element,$key));$entry.status='read'
                    if($entry.type -eq 'Real' -and $methods.ContainsKey('GetPropertyRealUnit')){
                        $m=$methods['GetPropertyRealUnit'];$par=@($m.GetParameters());$args3=New-Object 'object[]' 4;$args3[0]=$element;$args3[1]=$key;$args3[2]=[Activator]::CreateInstance($par[2].ParameterType.GetElementType())
                        [void](Invoke-TsmDraftGetter $m $service $args3)
                        $entry.unit=[ordered]@{type=[string]$args3[2];symbol=[string]$args3[3]}
                    }
                }
            }catch{Assert-TsmDraftIdle;$entry.status='partial';$result.warnings+=@($key+': '+$_.Exception.Message)}
        }
    }catch{Assert-TsmDraftIdle;$result.warnings+=@($_.Exception.Message)}
    return $result
}

function Invoke-TsmDraftingAudit($Report,[switch]$SelectDrawing,[switch]$DeepScan,[switch]$NativeCatalog,[switch]$SavePdf,[string]$OutputDirectory){
    $ns='TopSolid.Cad.Drafting.Automating.';$kn='TopSolid.Kernel.Automating.'
    $dt=Get-TsmDraftInterface ($ns+'IDraftings');$dim=Get-TsmDraftInterface ($ns+'IDimensions');$tt=Get-TsmDraftInterface ($ns+'ITables')
    $docType=Get-TsmDraftInterface ($kn+'IDocuments');$elType=Get-TsmDraftInterface ($kn+'IElements');$appType=Get-TsmDraftInterface ($kn+'IApplication')
    # All signatures checked before connecting. No fallback calls with different argument types.
    $open=Get-TsmDraftMethod $docType 'GetOpenDocuments' @()
    $dirty=Get-TsmDraftMethod $docType 'IsDirty' @('DocumentId')
    $name=Get-TsmDraftMethod $docType 'GetName' @('DocumentId')
    $typeOf=Get-TsmDraftMethod $elType 'GetTypeFullName' @('ElementId')
    $friendly=$null;try{$m=Get-TsmDraftMethod $elType 'GetFriendlyName' @('ElementId');if($m.ReturnType -eq [string]){$friendly=$m}}catch{}
    $isDraft=Get-TsmDraftMethod $dt 'IsDrafting' @('DocumentId')
    $pages=Get-TsmDraftMethod $dt 'GetPageCount' @('DocumentId')
    $views=Get-TsmDraftMethod $dt 'GetDraftingViews' @('DocumentId')
    $viewScale=$null;try{$viewScale=Get-TsmDraftMethod $dt 'GetViewScaleFactor' @('ElementId') -Outputs}catch{$Report.warnings+=@('View scale signature not supported.')}
    $viewDims=Get-TsmDraftMethod $dim 'GetDimensions' @('ElementId')
    # IDraftings.GetDraftingDimensions is obsolete on 7.20; the user's proxy rejected it.
    # Discover the documented annotation inventory as a separate optional read-only path.
    $annotations=$null;$annotationType=$null;$at=$null
    try{
        $at=Get-TsmDraftInterface ($ns+'IAnnotations')
        $am=Get-TsmDraftMethod $at 'GetAnnotations' @('ElementId')
        $tm=Get-TsmDraftMethod $at 'GetAnnotationType' @('ElementId')
        if($am.ReturnType.IsGenericType -and $am.ReturnType.GetGenericTypeDefinition().FullName -ceq 'System.Collections.Generic.List`1' -and $am.ReturnType.GetGenericArguments()[0].Name -ceq 'ElementId' -and $tm.ReturnType.Name -ceq 'AnnotationType'){$annotations=$am;$annotationType=$tm}
    }catch{$Report.warnings+=@('Annotation inventory unavailable: '+$_.Exception.Message)}
    $data=Get-TsmDraftMethod $dim 'GetDimensionData' @('ElementId') -Outputs
    $expected=@('outGeometries','outVectors','outPrefix','outSuffix','outDisplayedText','outValue','outUnitType','outUnitSymbol')
    if((@($data.GetParameters()|Select-Object -Skip 1|ForEach-Object {$_.Name}) -join '|') -cne ($expected -join '|')){throw 'GetDimensionData output contract differs; reflection evidence only.'}
    $outTypes=@($data.GetParameters()|Select-Object -Skip 1|ForEach-Object {$_.ParameterType.GetElementType()})
    if(-not $outTypes[0].IsGenericType -or $outTypes[0].GetGenericTypeDefinition().FullName -cne 'System.Collections.Generic.List`1' -or $outTypes[0].GetGenericArguments()[0].Name -cne 'Point2D' -or -not $outTypes[1].IsGenericType -or $outTypes[1].GetGenericTypeDefinition().FullName -cne 'System.Collections.Generic.List`1' -or $outTypes[1].GetGenericArguments()[0].Name -cne 'Vector2D' -or $outTypes[2] -ne [string] -or $outTypes[3] -ne [string] -or $outTypes[4] -ne [string] -or $outTypes[5] -ne [double] -or $outTypes[6].Name -cne 'UnitType' -or $outTypes[7] -ne [string]){throw 'GetDimensionData CLR types differ; reflection evidence only.'}
    $secondary=$null;try{$secondary=Get-TsmDraftMethod $dim 'GetDimensionSecondaryData' @('ElementId') -Outputs}catch{$Report.warnings+=@('Secondary signature not supported: '+$_.Exception.Message)}
    if($secondary){foreach($p in @($secondary.GetParameters()|Select-Object -Skip 1)){$st=$p.ParameterType.GetElementType();if($st.IsGenericType -and $st.GetGenericTypeDefinition().FullName -ceq 'System.Collections.Generic.List`1'){$st=$st.GetGenericArguments()[0]};if(-not ($st.IsPrimitive -or $st.IsEnum -or $st -eq [string])){$Report.warnings+=@('Secondary output requires additional validation: '+$st.FullName);$secondary=$null;break}}}
    $style=$null;try{$style=Get-TsmDraftMethod $dim 'GetDimensionStyle' @('ElementId')}catch{$Report.warnings+=@('Style signature not supported: '+$_.Exception.Message)}
    # IDimensions.GetDimensions accepts a view ElementId, not a DocumentId.
    $propertyMethods=@{}
    try{$propertyMethods['GetProperties']=Get-TsmDraftMethod $elType 'GetProperties' @('ElementId')}catch{$Report.warnings+=@('Element property inventory unavailable.')}
    foreach($method in @('GetPropertyType','GetPropertyRealValue','GetPropertyTextValue','GetPropertyIntegerValue','GetPropertyBooleanValue')){
        try{$propertyMethods[$method]=Get-TsmDraftMethod $elType $method @('ElementId','String')}catch{}
    }
    try{
        $pm=Get-TsmDraftMethod $elType 'GetPropertyRealUnit' @('ElementId','String') -Outputs
        $pp=@($pm.GetParameters());if($pp.Count -eq 4 -and $pp[2].ParameterType.GetElementType().Name -eq 'UnitType' -and $pp[3].ParameterType.GetElementType() -eq [string]){$propertyMethods['GetPropertyRealUnit']=$pm}
    }catch{}
    $allElements=Get-TsmDraftMethod $elType 'GetElements' @('DocumentId')
    $tables=Get-TsmDraftMethod $tt 'GetDraftTables' @('DocumentId')
    $rows=Get-TsmDraftMethod $tt 'GetDraftTableRowCount' @('ElementId');$cols=Get-TsmDraftMethod $tt 'GetDraftTableColumnCount' @('ElementId')
    $cell=Get-TsmDraftMethod $tt 'ExportDraftTableCellValue' @('ElementId','Int32','Int32','Int32','String')
    # Optional getters confirmed in the 7.20.400.128 audit. Validate signatures before invoking.
    $cellText=$null;$cellElement=$null;$cellValueType=$null;$cellItem=$null;$cellParameter=$null;$cellImage=$null
    try{$m=Get-TsmDraftMethod $tt 'GetDraftTableCellText' @('ElementId','Int32','Int32','Int32');if($m.ReturnType -eq [string]){$cellText=$m}}catch{}
    try{$m=Get-TsmDraftMethod $tt 'GetDraftTableCellElement' @('ElementId','Int32','Int32','Int32');if($m.ReturnType.Name -ceq 'ElementId'){$cellElement=$m}}catch{}
    foreach($spec in @(@('GetDraftTableCellValueType','CellValueType','cellValueType'),@('GetDraftTableCellElementItem','ElementItemId','cellItem'),@('GetDraftTableCellParameter','SmartText','cellParameter'),@('GetDraftTableCellImage','Bitmap','cellImage'))){
        try{$m=Get-TsmDraftMethod $tt $spec[0] @('ElementId','Int32','Int32','Int32');if($m.ReturnType.Name -ceq $spec[1]){Set-Variable -Name $spec[2] -Value $m}}catch{$Report.warnings+=@('Optional cell getter unavailable: '+$spec[0])}
    }
    $cellType=Get-TsmDraftMethod $tt 'GetDraftTableCellType' @('ElementId','Int32','Int32')
    $split=Get-TsmDraftMethod $tt 'GetDraftTableSplitCellColumnCount' @('ElementId','Int32','Int32')
    $kh=Get-TsmDraftInterface ($kn+'TopSolidHost');$dh=Get-TsmDraftInterface ($ns+'TopSolidDraftingHost')
    $kc=Get-TsmDraftMethod $kh 'Connect' @('String');$dc=Get-TsmDraftMethod $dh 'Connect' @()
    if(-not $kc.IsStatic -or -not $dc.IsStatic){throw 'Host connection contract differs.'}
    foreach($m in @($views,$viewDims,$annotations,$tables,$allElements)|Where-Object {$_}){if(-not $m.ReturnType.IsGenericType -or $m.ReturnType.GetGenericTypeDefinition().FullName -cne 'System.Collections.Generic.List`1' -or $m.ReturnType.GetGenericArguments()[0].Name -cne 'ElementId'){throw ('Unexpected element list contract: '+$m.Name)}}
    if($dirty.ReturnType -ne [bool] -or $isDraft.ReturnType -ne [bool] -or $typeOf.ReturnType -ne [string] -or $rows.ReturnType -ne [int] -or $cols.ReturnType -ne [int] -or $cell.ReturnType -ne [string] -or $cellType.ReturnType.Name -cne 'CellType'){throw 'Unexpected read getter return contract.'}
    if(-not $appType.GetProperty('ActiveCommandFullName')){throw 'Active command guard unavailable.'}
    Write-TsmDraftStage 'Connexion lecture seule'
    [void]$kc.Invoke($null,[object[]]@('ToolsManager-Drafting-ReadOnly'))
    $script:DAConnected=$true
    $script:DAApplication=[TopSolid.Kernel.Automating.TopSolidHost]::Application
    Assert-TsmDraftIdle
    [void]$dc.Invoke($null,[object[]]@())
    $script:DADraftingConnected=$true
    $ds=[TopSolid.Cad.Drafting.Automating.TopSolidDraftingHost]::Draftings;$di=[TopSolid.Cad.Drafting.Automating.TopSolidDraftingHost]::Dimensions;$ts=[TopSolid.Cad.Drafting.Automating.TopSolidDraftingHost]::Tables
    $docs=[TopSolid.Kernel.Automating.TopSolidHost]::Documents;$els=[TopSolid.Kernel.Automating.TopSolidHost]::Elements
    $annotationService=$null;if($annotations){try{$annotationService=[TopSolid.Cad.Drafting.Automating.TopSolidDraftingHost]::Annotations}catch{$Report.warnings+=@('Annotation service unavailable: '+$_.Exception.Message);$annotations=$null}}
    $found=@(Get-TsmDraftCandidates $open $docs $isDraft $ds $name)
    $Report['reader_version']=if($NativeCatalog){'11.2.3-native-catalog-1'}elseif($DeepScan){'11.3-deep-scan-3'}else{'11.4-drafting-pdf'};$Report['selection']=[ordered]@{mode='none';candidates=@($found|ForEach-Object {[ordered]@{name=$_.name;revision=$_.revision;native_id=$_.native_id}});selected=$null}
    if($found.Count -gt 1 -and $SelectDrawing){Write-TsmDraftStage 'Choisir le plan dans la fenêtre de sélection'}
    $selected=Select-TsmDraftCandidate -Candidates $found -AllowPicker:$SelectDrawing
    if($null -eq $selected){$Report.selection.mode='cancelled';$Report.status='cancelled';Write-TsmDraftStage 'Sélection annulée';return}
    # The user may change the TopSolid session while the dialog is open. Recheck
    # the exact native identity (and the active-command guard) before any read.
    $current=@(Get-TsmDraftCandidates $open $docs $isDraft $ds $name)
    $selected=Confirm-TsmDraftCandidate $selected $current
    $Report.selection.mode=if($found.Count -eq 1){'single-drawing'}else{'explicit-selection'}
    $Report.selection.selected=[ordered]@{name=$selected.name;revision=$selected.revision;native_id=$selected.native_id}
    $d=$selected.document;$before=[bool](Invoke-TsmDraftGetter $dirty $docs @($d));$rev=$selected.revision
    Write-TsmDraftStage ('Plan sélectionné : '+$selected.name)
    $record=[ordered]@{revision=$rev;name=[string](Invoke-TsmDraftGetter $name $docs @($d));dirty_before=$before;dirty_after=$null;page_count=$null;views=@();dimensions=@();tables=@();skipped=@();dimension_inventory=@();chamfer_candidates=@()}
    $Report.documents+=@($record)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    try{
        $record.page_count=Invoke-TsmDraftGetter $pages $ds @($d)
        if($NativeCatalog){Invoke-TsmNativeElementCatalog $record $d $els $elType $ds $dt $di $dim $ts $tt $annotationService $at;return}
        Write-TsmDraftStage 'Lecture du tableau de cotations existant'
        $linkedIds=@{}
        foreach($t in (Invoke-TsmDraftGetter $tables $ts @($d))){
            $native=[string](Invoke-TsmDraftGetter $typeOf $els @($t))
            if($native -cne 'TopSolid.Cad.Drafting.DB.DimensionsTable.DimensionsTableEntity'){continue}
            $nr=[int](Invoke-TsmDraftGetter $rows $ts @($t));$nc=[int](Invoke-TsmDraftGetter $cols $ts @($t))
            if($nr -lt 0 -or $nc -lt 0 -or ([long]$nr*$nc) -gt 5000){throw 'Table size outside diagnostic budget.'}
            $table=[ordered]@{id=[string]$t.Id;native_type=$native;rows=$nr;columns=$nc;cells=@()};$record.tables+=@($table)
            for($r=0;$r -lt $nr;$r++){for($c=0;$c -lt $nc;$c++){
                $ct=[string](Invoke-TsmDraftGetter $cellType $ts @($t,$c,$r))
                $entry=[ordered]@{row=$r;column=$c;cell_type=$ct;text='';status='read'};$table.cells+=@($entry)
                if($ct -match 'Split'){
                    $n=[int](Invoke-TsmDraftGetter $split $ts @($t,$c,$r));$entry['split_count']=$n;$entry['split_values']=@();$entry.status='unread'
                    if($n -ge 1 -and $n -le 8){
                        for($j=0;$j -lt $n;$j++){
                            try{$entry.split_values+=@([string](Invoke-TsmDraftGetter $cell $ts @($t,$c,$r,$j,' | ')))}catch{Assert-TsmDraftIdle;$entry['warning']=$_.Exception.Message;break}
                        }
                    }
                    # No inferred order of upper/lower split tolerances.
                    continue
                }
                if($ct -eq 'Empty'){continue}
                if(-not $ct -or $ct -match 'Merged|None|Unknown|Image'){$entry.status='unread';continue}
                try{$entry.text=[string](Invoke-TsmDraftGetter $cell $ts @($t,$c,$r,0,' | '))}catch{Assert-TsmDraftIdle;$entry.status='unread';$entry['warning']=$_.Exception.Message}
                if($c -in @(1,2,3) -and ($DeepScan -or [string]::IsNullOrWhiteSpace($entry.text))){
                    $valueKind='Unknown'
                    if($cellValueType){try{$valueKind=[string](Invoke-TsmDraftGetter $cellValueType $ts @($t,$c,$r,0))}catch{Assert-TsmDraftIdle;$entry['value_type_warning']=$_.Exception.Message}}
                    $entry['value_type']=$valueKind
                    # Unclassified is the actual enum value returned by the 7.20 server.
                    # Probe only missing nominal cells; do not reinterpret blank tolerance cells.
                    $probeNominal=($DeepScan -and $c -eq 1 -and $valueKind -in @('Unclassified','Unknown') -and [string]::IsNullOrWhiteSpace($entry.text))
                    if($probeNominal){$entry['native_probe']='unclassified-nominal-v1'}
                    if([string]::IsNullOrWhiteSpace($entry.text)){
                        if($cellText -and ($valueKind -in @('Text','Unknown') -or $probeNominal)){
                            try{
                                $entry['native_cell_text']=[string](Invoke-TsmDraftGetter $cellText $ts @($t,$c,$r,0))
                                if(-not [string]::IsNullOrWhiteSpace($entry.native_cell_text)){$entry.text=$entry.native_cell_text;$entry.status='read';$entry['recovered_text']=$true}
                            }catch{Assert-TsmDraftIdle;$entry['text_warning']=$_.Exception.Message}
                        }
                        if($cellParameter -and ($valueKind -eq 'Parameter' -or ($probeNominal -and [string]::IsNullOrWhiteSpace($entry.text)))){
                            try{
                                $smart=Invoke-TsmDraftGetter $cellParameter $ts @($t,$c,$r,0)
                                $entry['parameter_type']=[string]$smart.Type;$entry['parameter_value']=[string]$smart.Value
                                # Only a Basic literal is independently interpretable. A formula or item needs evaluation evidence.
                                if($entry.parameter_type -ceq 'Basic' -and -not [string]::IsNullOrWhiteSpace($entry.parameter_value)){$entry.text=$entry.parameter_value;$entry.status='read';$entry['recovered_text']=$true}
                                elseif($valueKind -eq 'Parameter'){$entry.status='unread'}
                                if($probeNominal -and $smart.ElementId -and -not $smart.ElementId.IsEmpty -and $smart.ElementId.DocumentId.Equals($d)){
                                    $entry['parameter_element_id']=[string]$smart.ElementId.Id
                                    $entry['parameter_item_label']=[string]$smart.ItemLabel
                                    $entry['parameter_element_type']=[string](Invoke-TsmDraftGetter $typeOf $els @($smart.ElementId))
                                    if($friendly){$entry['parameter_friendly_name']=[string](Invoke-TsmDraftGetter $friendly $els @($smart.ElementId))}
                                }
                            }catch{Assert-TsmDraftIdle;$entry['parameter_warning']=$_.Exception.Message;if($valueKind -eq 'Parameter'){$entry.status='unread'}}
                        }
                        if($cellElement -and ($valueKind -in @('Element','Unknown') -or ($probeNominal -and [string]::IsNullOrWhiteSpace($entry.text)))){
                            try{
                                $linked=Invoke-TsmDraftGetter $cellElement $ts @($t,$c,$r,0)
                                if($linked -and $linked.PSObject.Properties['IsEmpty']){$entry['element_empty']=[bool]$linked.IsEmpty}
                                if($linked -and $linked.PSObject.Properties['DocumentId'] -and $linked.DocumentId.Equals($d) -and $linked.PSObject.Properties['Id'] -and $linked.Id -gt 0){
                                    $entry['linked_element_id']=[string]$linked.Id;$entry['linked_element_type']=[string](Invoke-TsmDraftGetter $typeOf $els @($linked))
                                    if($c -eq 1){$linkedIds[[string]$linked.Id]=$linked}else{$entry.status='unread'}
                                    if($friendly){$entry['linked_friendly_name']=[string](Invoke-TsmDraftGetter $friendly $els @($linked))}
                                }elseif($valueKind -eq 'Element' -and (-not $entry.Contains('element_empty') -or -not $entry.element_empty)){$entry.status='unread'}
                            }catch{Assert-TsmDraftIdle;$entry['element_warning']=$_.Exception.Message;if($valueKind -eq 'Element'){$entry.status='unread'}}
                        }
                        if($cellItem -and ($valueKind -eq 'ElementItem' -or ($probeNominal -and [string]::IsNullOrWhiteSpace($entry.text) -and -not $entry.Contains('linked_element_id')))){
                            try{
                                $itemId=Invoke-TsmDraftGetter $cellItem $ts @($t,$c,$r,0)
                                $entry['item_empty']=[bool]$itemId.IsEmpty
                                if(-not $itemId.IsEmpty -and $itemId.DocumentId.Equals($d)){
                                    $entry['item_owner_id']=[string]$itemId.ElementId.Id;$entry['item_type']=[string]$itemId.ItemType;$entry['item_label']=[string]$itemId.ItemLabel
                                    $entry['item_owner_type']=[string](Invoke-TsmDraftGetter $typeOf $els @($itemId.ElementId))
                                }
                                # An item is not the whole owner dimension. Do not copy its owner's value.
                                if(-not $itemId.IsEmpty){$entry.status='unread';if($friendly -and $itemId.DocumentId.Equals($d)){$entry['item_friendly_name']=[string](Invoke-TsmDraftGetter $friendly $els @($itemId.ElementId))}}
                            }catch{Assert-TsmDraftIdle;$entry['item_warning']=$_.Exception.Message;if($valueKind -eq 'ElementItem'){$entry.status='unread'}}
                        }
                        if($cellImage -and $valueKind -eq 'Image'){
                            $bmp=$null;$ms=$null
                            try{
                                $bmp=Invoke-TsmDraftGetter $cellImage $ts @($t,$c,$r,0)
                                if($bmp -and $bmp.Width -gt 0 -and $bmp.Height -gt 0){
                                    $entry['image_size']=@($bmp.Width,$bmp.Height)
                                    if(([long]$bmp.Width*$bmp.Height) -le 1000000){$ms=New-Object IO.MemoryStream;$bmp.Save($ms,[Drawing.Imaging.ImageFormat]::Png);if($ms.Length -le 262144){$entry['image_png_base64']=[Convert]::ToBase64String($ms.ToArray())}}
                                }
                            }catch{Assert-TsmDraftIdle;$entry['image_warning']=$_.Exception.Message}finally{if($ms){$ms.Dispose()};if($bmp){$bmp.Dispose()}}
                            $entry.status='unread'
                        }
                    }
                }
            }}
        }
        Write-TsmDraftStage 'Inventaire des vues et cotations'
        $ids=@{};$viewMap=@{};$annotationMap=@{};foreach($lk in $linkedIds.Keys){$ids[$lk]=$linkedIds[$lk]}
        $drawingViews=Invoke-TsmDraftGetter $views $ds @($d)
        foreach($v in $drawingViews){
            $vt=[string](Invoke-TsmDraftGetter $typeOf $els @($v));$vk=[string]$v.Id
            $vi=[ordered]@{id=$vk;native_type=$vt;scale=$null;page=$null};$record.views+=@($vi)
            # Provenance from GetDraftingViews plus conservative native view type check.
            if($vt -notmatch '^TopSolid\.Cad\.Drafting\.DB\..*ViewEntity$'){$record.skipped+=@("View $vk : $vt");continue}
            if($DeepScan -and $viewScale){$vi.scale=Read-TsmDraftOut $viewScale $ds $v}
            try{foreach($e in (Invoke-TsmDraftGetter $viewDims $di @($v))){$k=[string]$e.Id;$ids[$k]=$e;if(-not $viewMap.ContainsKey($k)){$viewMap[$k]=@()};if($viewMap[$k] -notcontains $vk){$viewMap[$k]+= $vk}}}catch{Assert-TsmDraftIdle;$Report.warnings+=@('GetDimensions view '+$vk+': '+$_.Exception.Message)}
            if($annotations -and $annotationService){
                try{
                    foreach($e in (Invoke-TsmDraftGetter $annotations $annotationService @($v))){
                        $k=[string]$e.Id
                        try{$ak=[string](Invoke-TsmDraftGetter $annotationType $annotationService @($e))}catch{Assert-TsmDraftIdle;$Report.warnings+=@('Annotation '+$k+': '+$_.Exception.Message);continue}
                        if(-not (@('LinearDimension','AngularDimension','ChamferDimension','CircleDimension') -ccontains $ak)){continue}
                        $annotationMap[$k]=$ak;$ids[$k]=$e
                        if(-not $viewMap.ContainsKey($k)){$viewMap[$k]=@()};if($viewMap[$k] -notcontains $vk){$viewMap[$k]+= $vk}
                    }
                }catch{Assert-TsmDraftIdle;$Report.warnings+=@('GetAnnotations view '+$vk+': '+$_.Exception.Message)}
            }
        }
        # Include sheet-level geometric dimensions that are not owned by a view.
        # GetElements(DocumentId) is present in the reflected 7.20 API.
        # ChamferTextEntity is Unclassified in GetAnnotations on 7.20, even when
        # a dimension table exists. Keep the bounded document inventory enabled.
        if($allElements){
        Write-TsmDraftStage 'Inventaire des cotes hors vues'
            foreach($e in (Invoke-TsmDraftGetter $allElements $els @($d))){
                $k=[string]$e.Id
                if($ids.ContainsKey($k)){continue}
                $et=[string](Invoke-TsmDraftGetter $typeOf $els @($e))
                if($et -match 'Dimension|Tolerance|Annotation|Chamfer|Detailing'){$record.dimension_inventory+=@([ordered]@{id=$k;native_type=$et})}
                # Chamfer notes can live outside the normal Dimensions namespace.
                # Classify using the public annotation API, not a guessed type name.
                if($et -ceq 'TopSolid.Cad.Drafting.DB.Detailing.Chamfers.ChamferTextEntity' -and $annotationType -and $annotationService){
                    $ev=[ordered]@{id=$k;native_type=$et};$record['chamfer_candidates']+=@($ev)
                    try{
                        if($friendly){$ev['friendly_name']=[string](Invoke-TsmDraftGetter $friendly $els @($e))}
                        $ak=[string](Invoke-TsmDraftGetter $annotationType $annotationService @($e));$ev['annotation_type']=$ak
                        # ChamferTextEntity is not a D2.DimensionEntity. Retain its identity;
                        # the generic dimension getter causes InvalidCast on this native class.
                    }catch{Assert-TsmDraftIdle;$ev['warning']=$_.Exception.Message}
                }
                if($et -match '^TopSolid\.Cad\.Drafting\.DB\.Dimensions\.(?:[A-Za-z0-9_]+\.)*(?:Linear|Diameter|Radial|Radius|Angular|Angle|Chamfer|HalfPart|Circle)DimensionEntity$'){$ids[$k]=$e}
            }
        }
        foreach($k in @($ids.Keys|Sort-Object)){
            $e=$ids[$k];$et=[string](Invoke-TsmDraftGetter $typeOf $els @($e))
            if($linkedIds.ContainsKey($k) -and -not $annotationMap.ContainsKey($k) -and $annotationType -and $annotationService){
                try{
                    $ak=[string](Invoke-TsmDraftGetter $annotationType $annotationService @($e))
                    if(@('LinearDimension','AngularDimension','ChamferDimension','CircleDimension') -ccontains $ak){$annotationMap[$k]=$ak}
                }catch{Assert-TsmDraftIdle;$Report.warnings+=@('Linked annotation '+$k+': '+$_.Exception.Message)}
            }
            $item=[ordered]@{key=($rev+'|'+$k);id=$k;native_type=$et;view_ids=@($viewMap[$k]|Where-Object {$_});data=$null;secondary=$null;style=$null;status='type-not-approved'}
            if($annotationMap.ContainsKey($k)){$item['annotation_type']=$annotationMap[$k]}
            $record.dimensions+=@($item)
            # Not styles, cell contents, creations, annotations, or unknown subclasses.
            if($et -notmatch '^TopSolid\.Cad\.Drafting\.DB\.Dimensions\.(?:[A-Za-z0-9_]+\.)*(?:Linear|Diameter|Radial|Radius|Angular|Angle|Chamfer|HalfPart|Circle)DimensionEntity$' -and -not $annotationMap.ContainsKey($k) -and -not ($linkedIds.ContainsKey($k) -and $et -ceq 'TopSolid.Cad.Drafting.DB.Dimensions.CellContentDimensionEntity')){continue}
            if($DeepScan -and $friendly){try{$item['friendly_name']=[string](Invoke-TsmDraftGetter $friendly $els @($e))}catch{Assert-TsmDraftIdle;$item['friendly_name_warning']=$_.Exception.Message}}
            Write-TsmDraftStage ('Lecture cote '+$k)
            try{$item.data=Read-TsmDraftOut $data $di $e}catch{
                Assert-TsmDraftIdle
                $item.status='dimension-read-unavailable';$record.skipped+=@('Dimension '+$k+': '+$_.Exception.Message)
                if($DeepScan){$item['property_evidence']=Read-TsmDraftPropertyEvidence $propertyMethods $els $e}
                continue
            }
            if($DeepScan -and $secondary){try{$item.secondary=Read-TsmDraftOut $secondary $di $e}catch{Assert-TsmDraftIdle;$item['secondary_warning']=$_.Exception.Message}}
            if($DeepScan -and $style){try{$item.style=Convert-TsmDraftRaw (Invoke-TsmDraftGetter $style $di @($e))}catch{Assert-TsmDraftIdle;$item['style_warning']=$_.Exception.Message}}
            if($DeepScan){$item['property_evidence']=Read-TsmDraftPropertyEvidence $propertyMethods $els $e}
            $item.status='raw-read'
            if([string]::IsNullOrWhiteSpace([string]$item.data.outDisplayedText) -and ($null -eq $item.data.outValue -or [double]::IsNaN([double]$item.data.outValue) -or [double]::IsInfinity([double]$item.data.outValue))){$item.status='dimension-read-unavailable'}
        }
        # Geometric tolerances and surface finish: typed IAnnotations getters only, per view.
        if($at -and $annotationService){
            Write-TsmDraftStage 'Lecture des tolérances géométriques et états de surface'
            $record['geometric_tolerances']=@();$record['surface_finishes']=@();$gdtSeen=@{};$sfSeen=@{}
            foreach($v in $drawingViews){
                $vk=[string]$v.Id
                foreach($spec in @(@('GetTolerancingAnnotations','gdt'),@('GetSurfaceFinishAnnotations','sf'))){
                    try{
                        $getter=Get-TsmDraftMethod $at $spec[0] @('ElementId')
                        if(-not $getter.ReturnType.IsGenericType -or $getter.ReturnType.GetGenericArguments()[0].Name -cne 'ElementId'){throw 'Unexpected element list signature.'}
                        foreach($e in (Invoke-TsmDraftGetter $getter $annotationService @($v))){
                            $k=[string]$e.Id
                            if($spec[1] -eq 'gdt'){
                                if($gdtSeen.ContainsKey($k)){if($gdtSeen[$k].view_ids -notcontains $vk){$gdtSeen[$k].view_ids+=@($vk)};continue}
                                $et=[string](Invoke-TsmDraftGetter $typeOf $els @($e))
                                $g=[ordered]@{key=($rev+'|'+$k);id=$k;native_type=$et;view_ids=@($vk);annotation_type=(Invoke-TsmDeepRead $at $annotationService 'GetAnnotationType' @('ElementId') @($e));geometric=$null}
                                # Datum feature symbols are also tolerancing annotations; only frames carry tolerance values.
                                if($et -match 'GeometricTolerance[^.]*Entity$' -and $et -notmatch 'Style|Folder'){$g.geometric=Read-TsmDeepGeometric $at $annotationService $e}
                                $gdtSeen[$k]=$g;$record.geometric_tolerances+=@($g)
                            }else{
                                if($sfSeen.ContainsKey($k)){if($sfSeen[$k].view_ids -notcontains $vk){$sfSeen[$k].view_ids+=@($vk)};continue}
                                $et=[string](Invoke-TsmDraftGetter $typeOf $els @($e))
                                $sf=[ordered]@{key=($rev+'|'+$k);id=$k;native_type=$et;view_ids=@($vk);text=(Invoke-TsmDeepRead $at $annotationService 'GetSurfaceFinishText' @('ElementId') @($e))}
                                $sfSeen[$k]=$sf;$record.surface_finishes+=@($sf)
                            }
                        }
                    }catch{Assert-TsmDraftIdle;$Report.warnings+=@($spec[0]+' view '+$vk+': '+$_.Exception.GetBaseException().Message)}
                }
            }
            if(-not $DeepScan){
                # Same enum vocabulary as the deep scan, so the converter can label symbols without guessing.
                $record['enum_values']=[ordered]@{}
                foreach($n in @('ToleranceSymbolType','ModifierType','ToleranceZoneType')){foreach($asm in @($at.Assembly,$elType.Assembly)){foreach($t in @($asm.GetExportedTypes()|Where-Object {$_.IsEnum -and $_.Name -ceq $n})){$record.enum_values[$t.FullName]=@([Enum]::GetNames($t))}}}
            }
        }
        if($DeepScan){Invoke-TsmDraftDeepScan $record $d $els $elType $allElements $typeOf $propertyMethods $ds $views $di $dim $annotationService $at}
        if(-not $DeepScan -and $record.chamfer_candidates.Count -gt 0){Export-TsmDraftRenderedText -Record $record -Document $d -Docs $docs}
        if($SavePdf){
            Write-TsmDraftStage 'Export PDF du plan original'
            $record['pdf_export']=Save-TsmDraftPdf $docs $docType $appType $d $OutputDirectory
        }
        Write-TsmDraftStage ('Cotes natives lues : '+@($record.dimensions|Where-Object {$_.status -eq 'raw-read'}).Count+' / '+$record.dimensions.Count)
    }finally{
        $clock.Stop();$record['read_elapsed_ms']=$clock.ElapsedMilliseconds
        # If a command started, do not call another getter, even for the final audit.
        try{Assert-TsmDraftIdle;$record.dirty_after=[bool](Invoke-TsmDraftGetter $dirty $docs @($d));$record.dirty_unchanged=($before -eq $record.dirty_after);if(-not $record.dirty_unchanged){throw 'Dirty state changed during read window.'}}catch{$Report.warnings+=@('Final dirty check: '+$_.Exception.Message);throw}
    }
}

function Save-TsmDraftPdf($docs,$docType,$appType,$document,[string]$directory){
    $result=[ordered]@{status='unavailable';file=$null;sha256=$null;error=$null}
    try{
        Assert-TsmDraftIdle
        $get=Get-TsmDraftMethod $appType 'GetExporterFileType' @('Int32') -Outputs
        $valid=Get-TsmDraftMethod $appType 'IsExporterValid' @('Int32')
        $can=Get-TsmDraftMethod $docType 'CanExport' @('Int32','DocumentId')
        $export=Get-TsmDraftMethod $docType 'Export' @('Int32','DocumentId','String')
        if($export.ReturnType -ne [void]){throw 'Unexpected Export signature.'}
        $count=[int]$script:DAApplication.ExporterCount
        if($count -lt 0 -or $count -gt 1000){throw 'Invalid exporter count.'}
        $matches=@()
        for($i=0;$i -lt $count;$i++){
            $args2=[object[]]@([int]$i,$null,$null)
            [void](Invoke-TsmDraftGetter $get $script:DAApplication $args2)
            if(@($args2[2]) -contains '.pdf'){
                if([bool](Invoke-TsmDraftGetter $valid $script:DAApplication @([int]$i)) -and [bool](Invoke-TsmDraftGetter $can $docs @([int]$i,$document))){$matches+=@([int]$i)}
            }
        }
        $result['eligible_exporters']=$matches
        if($matches.Count -ne 1){throw 'No unique eligible PDF exporter for this drawing.'}
        [void][IO.Directory]::CreateDirectory($directory)
        $target=Join-Path $directory 'Plan-original.pdf'
        if(Test-Path -LiteralPath $target){throw 'PDF already exists.'}
        [void](Invoke-TsmDraftGetter $export $docs @([int]$matches[0],$document,[string]$target))
        if(-not (Test-Path -LiteralPath $target -PathType Leaf)){throw 'Exporter did not create PDF.'}
        $stream=[IO.File]::OpenRead($target)
        try{$b=New-Object byte[] 5;if($stream.Read($b,0,5) -ne 5 -or [Text.Encoding]::ASCII.GetString($b) -cne '%PDF-'){throw 'Not a PDF file.'}}finally{$stream.Dispose()}
        $result.file='Plan-original.pdf';$result.sha256=(Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant();$result.status='saved'
    }catch{Assert-TsmDraftIdle;$result.error=$_.Exception.GetBaseException().Message;Write-Warning ('PDF : '+$result.error)}
    return $result
}
