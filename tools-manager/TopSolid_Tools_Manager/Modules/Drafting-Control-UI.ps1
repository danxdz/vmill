# Additive WinForms entry point. The native reader runs in an isolated Windows
# PowerShell process; its existing reflection and read-only guards are unchanged.
function Invoke-TsmControlProcess {
    param([string]$Executable,[string[]]$Arguments,[string]$Stage,[switch]$AllowCancelled)
    [void](Set-UiBusyMessage $Stage)
    $previousPreference=$ErrorActionPreference
    $lines=New-Object 'System.Collections.Generic.List[string]'
    try {
        $ErrorActionPreference='Continue'
        & $Executable @Arguments 2>&1 | ForEach-Object {
            $line=[string]$_
            $lines.Add($line)
            if ($line.Trim()) { [void](Set-UiBusyMessage $line); [void](Write-Log ('Drafting control: '+$line)) }
        }
        $code=$LASTEXITCODE
    } finally { $ErrorActionPreference=$previousPreference }
    if ($AllowCancelled -and $code -eq 2) { return 2 }
    if ($code -ne 0) { throw ('Process failed (exit '+$code+'): '+(($lines | Select-Object -Last 8) -join "`r`n")) }
}

function Initialize-TsmDraftingControlTab {
    param($Tabs,[string]$AppRoot,[string]$KernelBin)
    $script:TsmControlRoot=$AppRoot
    $script:TsmControlEdits=Join-Path $AppRoot 'Inspection\Corrections.json'
    $script:TsmControlKernelBin=$KernelBin
    $script:TsmControlReport=$null
    $script:TsmControlAudit=$null
    $script:TsmControlRows=@(); $script:TsmControlFilters=@{}; $script:TsmControlGrade='m'
    $tab=New-Object System.Windows.Forms.TabPage
    $tab.Text='Contrôle cotes'
    [void]$Tabs.TabPages.Add($tab)
    $layout=New-Object System.Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill'; $layout.ColumnCount=1; $layout.RowCount=3
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([Windows.Forms.SizeType]::AutoSize)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,55)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))
    $tab.Controls.Add($layout)
    $bar=New-Object System.Windows.Forms.FlowLayoutPanel
    $bar.Dock='Fill'; $bar.WrapContents=$true; $bar.AutoSize=$true; $bar.AutoSizeMode='GrowAndShrink'
    $bar.Padding=New-Object System.Windows.Forms.Padding(5,5,5,3)
    $layout.Controls.Add($bar,0,0)
    $read=New-Object System.Windows.Forms.Button
    $read.Text='Lire le plan'; $read.AutoSize=$true; $bar.Controls.Add($read)
    $import=New-Object System.Windows.Forms.Button
    $import.Text='Importer'; $import.AutoSize=$true; $bar.Controls.Add($import)
    $isoLabel=New-Object System.Windows.Forms.Label
    $isoLabel.Text='ISO 2768 :'; $isoLabel.AutoSize=$true; $isoLabel.Margin=New-Object System.Windows.Forms.Padding(3,8,3,3)
    $bar.Controls.Add($isoLabel)
    $script:TsmControlIsoCombo=New-Object System.Windows.Forms.ComboBox
    $script:TsmControlIsoCombo.DropDownStyle='DropDownList'; $script:TsmControlIsoCombo.Width=105
    $script:TsmControlIsoCombo.Items.AddRange(@('m - moyen','f - fin','Off'))
    $script:TsmControlIsoCombo.SelectedIndex=0; $bar.Controls.Add($script:TsmControlIsoCombo)
    $script:TsmControlScope=New-Object System.Windows.Forms.ComboBox
    $script:TsmControlScope.DropDownStyle='DropDownList'; $script:TsmControlScope.Width=120
    $script:TsmControlScope.Items.AddRange(@('Toutes les cotes','Sélection'))
    $script:TsmControlScope.SelectedIndex=0; $bar.Controls.Add($script:TsmControlScope)
    $script:TsmControlCsvButton=New-Object System.Windows.Forms.Button
    $script:TsmControlCsvButton.Text='CSV Excel'; $script:TsmControlCsvButton.AutoSize=$true; $script:TsmControlCsvButton.Enabled=$false; $bar.Controls.Add($script:TsmControlCsvButton)
    $script:TsmControlCapButton=New-Object System.Windows.Forms.Button
    $script:TsmControlCapButton.Text='CAP SPC'; $script:TsmControlCapButton.AutoSize=$true; $script:TsmControlCapButton.Enabled=$false; $bar.Controls.Add($script:TsmControlCapButton)
    $more=New-Object System.Windows.Forms.Button
    $more.Text='Plus...'; $more.AutoSize=$true; $bar.Controls.Add($more)
    $menu=New-Object System.Windows.Forms.ContextMenuStrip
    $more.ContextMenuStrip=$menu
    $more.Add_Click({param($sender,$e) $sender.ContextMenuStrip.Show($sender,0,$sender.Height)})
    $selectAll=$menu.Items.Add('Tout sélectionner (visible)')
    $clearSelection=$menu.Items.Add('Désélectionner')
    $resetFilters=$menu.Items.Add('Effacer les filtres')
    $editButton=$menu.Items.Add('Corriger cote / ajustement')
    $resetButton=$menu.Items.Add('Annuler corrections (sélection)')
    $previewButton=$menu.Items.Add('Aperçu SPC')
    $angleCap=$menu.Items.Add('CAP angles/GPS (essai)')
    $anglePreview=$menu.Items.Add('Aperçu SPC angles/GPS (essai)')
    $angleCap.Add_Click({Export-TsmControlSelection -Mode cap -Experimental -AllRows:($script:TsmControlScope.SelectedIndex -eq 0)})
    $anglePreview.Add_Click({Export-TsmControlSelection -Mode preview -Experimental -AllRows:($script:TsmControlScope.SelectedIndex -eq 0)})
    $script:TsmControlHtmlButton=$menu.Items.Add('Contrôle HTML'); $script:TsmControlHtmlButton.Enabled=$false
    $script:TsmControlFolderButton=$menu.Items.Add('Dossier de preuves'); $script:TsmControlFolderButton.Enabled=$false
    $editButton.Add_Click({Edit-TsmControlRows -Action manual})
    $resetButton.Add_Click({Edit-TsmControlRows -Action reset})
    $previewButton.Add_Click({Export-TsmControlSelection -Mode preview -AllRows:($script:TsmControlScope.SelectedIndex -eq 0)})
    $script:TsmControlStatus=New-Object System.Windows.Forms.Label
    $script:TsmControlStatus.Dock='Fill'; $script:TsmControlStatus.Padding=New-Object System.Windows.Forms.Padding(8,3,8,3)
    $script:TsmControlStatus.Text='Ouvrir un plan TopSolid, puis cliquer sur Lire le plan.'
    $layout.Controls.Add($script:TsmControlStatus,0,1)
    $script:TsmControlGrid=New-Object System.Windows.Forms.DataGridView
    $g=$script:TsmControlGrid
    $g.Dock='Fill'; $g.ReadOnly=$true; $g.AllowUserToAddRows=$false; $g.AllowUserToDeleteRows=$false
    $g.AutoSizeColumnsMode='DisplayedCells'; $g.SelectionMode='FullRowSelect'; $g.MultiSelect=$true
    Set-TsmGridAppearance $g
    $columns=[ordered]@{document='Plan';table_id='Table';marker='Repère / ID';label='Cote';type='Type';nominal='Nominal';native_nominal_mm='Nominal API mm*';native_angle_deg='Angle API °*';unit='Unité';lower='Tol-';upper='Tol+';minimum='Min';maximum='Max';source_column_5='Page';source_column_6='Zone';fit_code='Ajustement';inspection_comment='Commentaire contrôle';tolerance_origin='Origine tolérance';status='Statut'}
    $script:TsmControlHeaders=$columns
    foreach($key in $columns.Keys){[void]$g.Columns.Add($key,$columns[$key]); $g.Columns[$key].SortMode='Automatic'}
    $detailColumns=@('document','table_id','native_nominal_mm','native_angle_deg','inspection_comment')
    foreach($key in $detailColumns){$g.Columns[$key].Visible=$false}
    $details=$menu.Items.Add('Afficher les colonnes détaillées'); $details.CheckOnClick=$true
    $details.Add_Click({param($sender,$e) foreach($key in @('document','table_id','native_nominal_mm','native_angle_deg','inspection_comment')){$script:TsmControlGrid.Columns[$key].Visible=$sender.Checked}})
    $layout.Controls.Add($g,0,2)
    $selectAll.Add_Click({ if(-not $script:UiBusyActive){$script:TsmControlGrid.ClearSelection(); foreach($row in $script:TsmControlGrid.Rows){if($row.Visible){$row.Selected=$true}}} })
    $clearSelection.Add_Click({$script:TsmControlGrid.ClearSelection()})
    $resetFilters.Add_Click({$script:TsmControlFilters=@{}; Update-TsmControlFilters})
    $script:TsmControlIsoCombo.Add_SelectedIndexChanged({
        if($script:UiBusyActive){return}
        $script:TsmControlGrade=@('m','f','off')[$script:TsmControlIsoCombo.SelectedIndex]
        if($script:TsmControlReport -and $script:TsmControlAudit){Invoke-TsmControlAction -AuditPath $script:TsmControlAudit}
    })
    $g.Add_ColumnHeaderMouseClick({param($sender,$e) if($e.Button -eq [Windows.Forms.MouseButtons]::Right -and $e.ColumnIndex -ge 0 -and -not $script:UiBusyActive){ Show-TsmControlHeaderFilter $e.ColumnIndex }})
    $g.Add_SortCompare({param($sender,$e)
        if($e.Column.Name -in @('marker','nominal','native_nominal_mm','lower','upper','minimum','maximum')){
            $a=[decimal]0; $b=[decimal]0
            $culture=[Globalization.CultureInfo]::InvariantCulture
            $style=[Globalization.NumberStyles]::Float
            $va=[decimal]::TryParse(([string]$e.CellValue1).Replace(',','.'),$style,$culture,[ref]$a)
            $vb=[decimal]::TryParse(([string]$e.CellValue2).Replace(',','.'),$style,$culture,[ref]$b)
            if($va -and $vb){$e.SortResult=$a.CompareTo($b); $e.Handled=$true}
            elseif($va -ne $vb){$e.SortResult=if($va){-1}else{1}; $e.Handled=$true}
        }
    })
    $read.Add_Click({ Invoke-TsmControlAction -ReadNative })
    $import.Add_Click({
        if($script:UiBusyActive){return}
        $dialog=New-Object System.Windows.Forms.OpenFileDialog
        $dialog.Filter='CSV TopSolid ou audit JSON (*.csv;*.json)|*.csv;*.json|CSV TopSolid (*.csv)|*.csv|Audit TopSolid (*.json)|*.json'
        try { if($dialog.ShowDialog() -eq [Windows.Forms.DialogResult]::OK){Invoke-TsmControlAction -AuditPath $dialog.FileName} }
        finally { $dialog.Dispose() }
    })
    $script:TsmControlHtmlButton.Add_Click({ Open-TsmControlOutput 'Controle-cotes.html' })
    $script:TsmControlCsvButton.Add_Click({ Export-TsmControlSelection -Mode csv -AllRows:($script:TsmControlScope.SelectedIndex -eq 0) })
    $script:TsmControlCapButton.Add_Click({ Export-TsmControlSelection -Mode cap -AllRows:($script:TsmControlScope.SelectedIndex -eq 0) })
    $g.Add_CellDoubleClick({param($sender,$e) if($e.RowIndex -ge 0){Edit-TsmControlRows -Action manual}})
    $g.Add_KeyDown({param($sender,$e) if($e.Control -and $e.KeyCode -eq [Windows.Forms.Keys]::A){$sender.ClearSelection();foreach($r in $sender.Rows){if($r.Visible){$r.Selected=$true}};$e.Handled=$true;$e.SuppressKeyPress=$true}})
    $script:TsmControlFolderButton.Add_Click({
        if($script:TsmControlAudit -and (Test-Path -LiteralPath $script:TsmControlAudit -PathType Leaf)){
            Invoke-Item -LiteralPath (Split-Path -Parent $script:TsmControlAudit)
        }
    })
}

function Update-TsmControlFilters {
    $g=$script:TsmControlGrid
    $g.CurrentCell=$null
    $visible=0
    foreach($row in $g.Rows){
        $show=$true
        foreach($key in $script:TsmControlFilters.Keys){
            if([string]$row.Cells[$key].Value -cne [string]$script:TsmControlFilters[$key]){$show=$false;break}
        }
        if(-not $show){$row.Selected=$false}
        $row.Visible=$show
        if($show){$visible++}
    }
    foreach($col in $g.Columns){$col.HeaderText=[string]$script:TsmControlHeaders[$col.Name]+$(if($script:TsmControlFilters.ContainsKey($col.Name)){' [filtré]'}else{''})}
    if($script:TsmControlReport){$script:TsmControlStatus.Text=('{0} / {1} cotes visibles | Toutes les cotes = sans filtre. Sélection = lignes visibles. ISO {2} : propositions à vérifier.' -f $visible,$g.Rows.Count,$script:TsmControlGrade)}
}
function Show-TsmControlHeaderFilter([int]$ColumnIndex){
    $g=$script:TsmControlGrid
    $key=$g.Columns[$ColumnIndex].Name
    $menu=New-Object Windows.Forms.ContextMenuStrip
    $clear=$menu.Items.Add('(Toutes les valeurs)');$clear.Tag=@{key=$key;clear=$true}
    $action={param($sender,$e)
        $info=$sender.Tag
        if($info.clear){$script:TsmControlFilters.Remove($info.key)}else{$script:TsmControlFilters[$info.key]=[string]$info.value}
        Update-TsmControlFilters
    }
    $clear.Add_Click($action)
    $values=@($g.Rows | ForEach-Object {[string]$_.Cells[$key].Value} | Sort-Object -Unique -CaseSensitive)
    foreach($value in $values){
        $item=$menu.Items.Add($(if([string]::IsNullOrEmpty($value)){'(Vide)'}else{$value}))
        $item.Tag=@{key=$key;clear=$false;value=$value}; $item.Add_Click($action)
        if($script:TsmControlFilters.ContainsKey($key) -and [string]$script:TsmControlFilters[$key] -ceq $value){$item.Checked=$true}
    }
    $menu.Add_Closed({param($sender,$e) $sender.Dispose()})
    $menu.Show([Windows.Forms.Cursor]::Position)
}

function Open-TsmControlOutput([string]$Name){
    if($script:TsmControlReport){
        $path=Join-Path $script:TsmControlReport $Name
        if(Test-Path -LiteralPath $path -PathType Leaf){Invoke-Item -LiteralPath $path}
    }
}

function Invoke-TsmControlAction {
    param([switch]$ReadNative,[string]$AuditPath)
    if($script:UiBusyActive){return}
    $previousSelection=@()
    if($AuditPath -and $script:TsmControlAudit -and $AuditPath -eq $script:TsmControlAudit){
        $previousSelection=@($script:TsmControlGrid.SelectedRows | ForEach-Object {$script:TsmControlRows[[int]$_.Tag].evidence_key})
    }
    try {
        $script:TsmControlReport=$null; $script:TsmControlAudit=$null
        $script:TsmControlRows=@(); $script:TsmControlFilters=@{}
        $script:TsmControlIsoCombo.Enabled=$false
        $script:TsmControlGrid.Rows.Clear()
        Update-TsmControlFilters
        $script:TsmControlHtmlButton.Enabled=$false; $script:TsmControlCsvButton.Enabled=$false; $script:TsmControlCapButton.Enabled=$false; $script:TsmControlFolderButton.Enabled=$false
        $script:TsmControlStatus.Text='Lecture en cours...'
        Invoke-WithBusy 'Contrôle dimensionnel' {
            $root=$script:TsmControlRoot
            $python=Join-Path $root 'CadBackend\runtime\python.exe'
            $converter=Join-Path $root 'Build-DraftingControl.py'
            if(-not (Test-Path -LiteralPath $python -PathType Leaf) -or -not (Test-Path -LiteralPath $converter -PathType Leaf)){throw 'Runtime CAD portable ou convertisseur manquant.'}
            # Keep reports in a new directory under the app, where the portable runtime
            # is known to write successfully. Never overwrite an existing audit/report.
            $run=Join-Path $root ('Drafting-audit-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
            if($ReadNative){
                $probe=Join-Path $root 'Read-DraftingDimensions.ps1'
                $exe=Join-Path $PSHOME 'powershell.exe'
                if(-not (Test-Path -LiteralPath $probe -PathType Leaf)){throw 'Lecteur de plan manquant.'}
                $AuditPath=Join-Path $run 'Drafting-dimensions.json'
                $script:TsmControlAudit=$AuditPath
                $readCode=Invoke-TsmControlProcess -AllowCancelled -Executable $exe -Arguments @('-NoProfile','-NonInteractive','-STA','-File',$probe,'-TopSolidBin',$script:TsmControlKernelBin,'-OutputDirectory',$run,'-SelectDrawing') -Stage 'Lecture native du plan (lecture seule)'
            } else {
                if(-not (Test-Path -LiteralPath $AuditPath -PathType Leaf)){throw 'Audit JSON introuvable.'}
                [void][IO.Directory]::CreateDirectory($run)
                $copy=Join-Path $run ([IO.Path]::GetFileName($AuditPath))
                [IO.File]::Copy($AuditPath,$copy,$false)
                if([IO.Path]::GetExtension($AuditPath) -ieq '.json'){
                    $imported=[IO.File]::ReadAllText($AuditPath)|ConvertFrom-Json
                    foreach($drawing in @($imported.documents)){
                        if(-not $drawing.PSObject.Properties['rendered_text']){continue}
                        $ev=$drawing.rendered_text
                        if($ev.status -ne 'exported'){continue}
                        if($ev.file -cne 'Native-drawing.dxf' -or $ev.revision -cne $drawing.revision){throw 'Identité du DXF associé invalide.'}
                        $companion=Join-Path (Split-Path -Parent $AuditPath) 'Native-drawing.dxf'
                        if(Test-Path -LiteralPath $companion -PathType Leaf){
                            if((Get-FileHash -LiteralPath $companion -Algorithm SHA256).Hash -ine $ev.sha256){throw 'Le DXF associé a changé.'}
                            [IO.File]::Copy($companion,(Join-Path $run 'Native-drawing.dxf'),$false)
                        }
                    }
                }
                $AuditPath=$copy; $script:TsmControlAudit=$AuditPath
            }
            if(-not (Test-Path -LiteralPath $AuditPath -PathType Leaf)){throw 'Aucun audit généré.'}
            if($ReadNative -and $readCode -eq 2){
                $script:TsmControlStatus.Text='Lecture annulée.'
                $script:TsmControlFolderButton.Enabled=$true
                Write-Log 'Drafting control: sélection annulée.'
                return
            }
            $report=Join-Path $run 'Controle-cotes'
            Invoke-TsmControlProcess -Executable $python -Arguments @($converter,$AuditPath,'--out',$report,'--iso',$script:TsmControlGrade,'--edits',$script:TsmControlEdits) -Stage 'Construction du tableau de contrôle'
            $json=Join-Path $report 'Controle-cotes.json'
            $data=[IO.File]::ReadAllText($json) | ConvertFrom-Json
            if($data.schema -cne 'tsm-inspection-table-preview/1' -or $data.review_required -ne $true){throw 'Format de contrôle inattendu.'}
            $rows=@($data.rows)
            $script:TsmControlRows=$rows
            foreach($r in $rows){
                $i=$script:TsmControlGrid.Rows.Add()
                $row=$script:TsmControlGrid.Rows[$i]
                $row.Tag=[int]$i
                foreach($col in $script:TsmControlGrid.Columns){
                    $prop=$r.PSObject.Properties[$col.Name];$value=if($null -ne $prop){$prop.Value}else{$null}
                    if($null -ne $value){$row.Cells[$col.Name].Value=[string]$value}
                }
                $row.Cells['status'].Value=switch($r.status){
                    'limits-from-table-review' {'Limites lues - à vérifier'}
                    'limits-from-native-review' {'Limites natives - à vérifier'}
                    'limits-from-iso-proposal' {'ISO proposé - à confirmer'}
                    'limits-from-fit-review' {'Ajustement - à vérifier'}
                    'limits-from-manual-review' {'Correction - plan vérifié'}
                    'annotation-text-unavailable' {'Chanfrein natif : texte non exposé'}
                    'dxf-table-review' {'DXF : vérifier le plan'}
                    'native-angle-review' {'Angle affiché : vérifier le plan'}
                    'nominal-missing' {'Nominal manquant'}
                    'nominal-conflict' {'Nominal API / affichage différent'}
                    default {'Tolérance à vérifier'}
                }
                if($r.status -notin @('limits-from-table-review','limits-from-native-review','limits-from-fit-review','limits-from-manual-review')){$row.DefaultCellStyle.ForeColor=[Drawing.Color]::FromArgb(144,92,16)}
            }
            $script:TsmControlGrid.ClearSelection()
            foreach($row in $script:TsmControlGrid.Rows){if($previousSelection -contains $rows[[int]$row.Tag].evidence_key){$row.Selected=$true}}
            $bounded=@($rows | Where-Object {$_.status -in @('limits-from-table-review','limits-from-native-review','limits-from-fit-review','limits-from-manual-review')}).Count
            $proposed=@($rows | Where-Object {$_.status -eq 'limits-from-iso-proposal'}).Count
            $script:TsmControlReport=$report
            $script:TsmControlHtmlButton.Enabled=$true; $script:TsmControlCsvButton.Enabled=$true; $script:TsmControlCapButton.Enabled=$true; $script:TsmControlFolderButton.Enabled=$true
            $script:TsmControlStatus.Text=('{0} cotes · {1} intervalles · {2} propositions ISO · {3} à vérifier. Double-clic : corriger · clic droit : filtrer.' -f $rows.Count,$bounded,$proposed,($rows.Count-$bounded-$proposed))
            if($data.PSObject.Properties['rendered_chamfer_candidates']){
                $renderedCount=0;foreach($pack in @($data.rendered_chamfer_candidates)){$renderedCount+=@($pack.candidates).Count}
                $matched=@($rows | Where-Object {$_.PSObject.Properties['rendered_evidence']}).Count
                if($matched){$script:TsmControlStatus.Text+=(' | DXF : '+$matched+' composantes à vérifier.')}
                elseif($renderedCount){$script:TsmControlStatus.Text+=(' | '+$renderedCount+' textes DXF sans rapprochement fiable : Contrôle HTML.')}
            }
            Write-Log ('Drafting control: '+$script:TsmControlStatus.Text)
        }
    } catch {
        $script:TsmControlGrid.Rows.Clear()
        $script:TsmControlReport=$null
        $script:TsmControlHtmlButton.Enabled=$false; $script:TsmControlCsvButton.Enabled=$false; $script:TsmControlCapButton.Enabled=$false
        $script:TsmControlFolderButton.Enabled=($script:TsmControlAudit -and (Test-Path -LiteralPath $script:TsmControlAudit -PathType Leaf))
        $script:TsmControlStatus.Text='Lecture bloquée ou format non pris en charge. Consulter les preuves.'
        Write-Log ('Drafting control: '+$_.Exception.Message) 'WARN'
        [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Contrôle cotes - lecture seule')
    } finally { $script:TsmControlIsoCombo.Enabled=$true }
}

# Same admission rules as SPC Atelier (Export-DraftingSelection.py, CAP_KINDS).
function Test-TsmControlCapEligible {
    param($Row,[bool]$Experimental)
    if($Row.status -notin @('limits-from-table-review','limits-from-native-review','limits-from-iso-proposal','limits-from-fit-review','limits-from-manual-review')){return $false}
    if($Row.PSObject.Properties['chamfer_angle'] -and $null -ne $Row.chamfer_angle){return $false}
    if($Row.unit -eq 'mm' -and $Row.type -in @('linear','diameter','radius','chamfer')){return $true}
    return ($Experimental -and (($Row.unit -eq '°' -and $Row.type -eq 'angle') -or ($Row.unit -eq 'mm' -and $Row.type -eq 'geometric')))
}
function Test-TsmControlAttribute {
    param($Row)
    return ($Row.type -eq 'qualitative' -and $Row.status -eq 'visual-review' -and -not [string]::IsNullOrWhiteSpace([string]$Row.label))
}

function Export-TsmControlSelection {
    param([ValidateSet('csv','cap','preview')][string]$Mode,[switch]$AllRows,[switch]$Experimental)
    if($script:UiBusyActive -or -not $script:TsmControlReport){return}
    $grid=$script:TsmControlGrid
    $indices=@(if($AllRows){foreach($row in $grid.Rows){[int]$row.Tag}}else{foreach($row in $grid.SelectedRows){if($row.Visible){[int]$row.Tag}}})
    $indices=@($indices | Sort-Object -Unique)
    if($indices.Count -eq 0){[void][Windows.Forms.MessageBox]::Show('Sélectionnez des lignes avec Ctrl ou Maj.','Export contrôle');return}
    $pn=''; $review=$false; $isoConfirmed=$false; $attributesConfirmed=$false; $request=$null; $dialog=$null
    try {
        if($Mode -in @('cap','preview')){
            if($Experimental -and [Windows.Forms.MessageBox]::Show('Export angles/GPS non validé dans SPC Vision. Utiliser uniquement une base de test. Continuer ?','CAP angles/GPS — essai',[Windows.Forms.MessageBoxButtons]::YesNo) -ne [Windows.Forms.DialogResult]::Yes){return}
            # Direct all export includes every eligible row, independent of filters.
            # Never silently discard unsupported rows or alter a selected export.
            $excluded=@(); $eligible=@()
            $attributes=@($indices | ForEach-Object {$script:TsmControlRows[$_]} | Where-Object {Test-TsmControlAttribute $_})
            if($attributes.Count){
                $question="Inclure ces exigences comme contrôles conformité/non-conformité (type A, sans cote numérique) ? Vérifier le critère et la méthode sur le plan :`r`n`r`n"+(@($attributes | ForEach-Object {[string]$_.marker+' : '+$_.label}) -join "`r`n")
                $attributesConfirmed=([Windows.Forms.MessageBox]::Show($question,'Contrôles par attribut',[Windows.Forms.MessageBoxButtons]::YesNo) -eq [Windows.Forms.DialogResult]::Yes)
            }
            foreach($i in $indices){
                $r=$script:TsmControlRows[$i]
                if((Test-TsmControlCapEligible $r ([bool]$Experimental)) -or ($attributesConfirmed -and (Test-TsmControlAttribute $r))){$eligible+=@($i)}
                else{
                    $reason=if($r.type -eq 'angle' -and -not $Experimental){'angle : limites à vérifier et export angles/GPS (essai)'}elseif($r.type -eq 'geometric' -and -not $Experimental){'GPS : export angles/GPS (essai)'}elseif($r.status -eq 'dxf-table-review'){'texte du plan à confirmer ; Corriger > edge-iso (hauteur) ou angle-iso (côté court)'}elseif($r.status -eq 'native-angle-review'){'angle 0° ou annotation ambiguë : corriger depuis le plan'}else{[string]$r.status}
                    $excluded+=@(('Repère '+$r.marker+' : '+$r.label+' ('+$reason+')'))
                }
            }
            if($eligible.Count -eq 0){throw ('Aucune cote admissible. '+($excluded -join "`r`n"))}
            if(-not $AllRows -and $excluded.Count -gt 0){throw ('Corrigez ou désélectionnez ces cotes : '+($excluded -join "`r`n"))}
            $indices=@($eligible)
            $isoRows=@($indices | ForEach-Object {$script:TsmControlRows[$_]} | Where-Object {$_.status -eq 'limits-from-iso-proposal'})
            $grades=@($isoRows | ForEach-Object {$_.iso_class} | Sort-Object -Unique) -join ', '
            Add-Type -AssemblyName Microsoft.VisualBasic
            $pn=[Microsoft.VisualBasic.Interaction]::InputBox('PN / produit SPC :','Export CAP SPC','')
            if([string]::IsNullOrWhiteSpace($pn)){return}
            $msg=('{0} cote(s) prêtes pour export | {1} proposition(s) ISO | {2} exclue(s).' -f $indices.Count,$isoRows.Count,$excluded.Count)+"`r`nPN : $pn`r`n"
            if($isoRows.Count -gt 0){$msg+=('ISO 2768-1:1989 classe(s) '+$grades+' : confirmer sur le plan que ces cotes ne portent aucune tolérance individuelle et que les nominaux sont exacts.')+"`r`n"}
            if($excluded.Count -gt 0){$msg+="`r`nCotes exclues :`r`n"+($excluded -join "`r`n")+"`r`n"}
            $msg+="`r`nConfirmez le PN, la révision, les unités et toutes les limites sur le plan original. Import SPC sur base de test uniquement. Continuer ?"
            if([Windows.Forms.MessageBox]::Show($msg,'Vérification CAP SPC',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning) -ne [Windows.Forms.DialogResult]::Yes){return}
            $isoConfirmed=($isoRows.Count -gt 0)
            $review=$true
        }
        $destination=$null
        if($Mode -eq 'preview'){
            $destination=Join-Path $script:TsmControlReport ('SPC-preview-'+[guid]::NewGuid().ToString('N')+'.txt')
        }else{
        $dialog=New-Object Windows.Forms.SaveFileDialog
        $dialog.Filter=if($Mode -eq 'cap'){'SPC Vision CAP (*.cap)|*.cap'}else{'CSV Excel (*.csv)|*.csv'}
        $dialog.DefaultExt=$Mode; $dialog.AddExtension=$true; $dialog.OverwritePrompt=$true
        $dialog.FileName=if($Mode -eq 'cap'){'Controle-SPC.cap'}elseif($AllRows){'Controle-cotes.csv'}else{'Controle-selection.csv'}
        if($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK){return}
        $destination=$dialog.FileName
        }
        $request=Join-Path $script:TsmControlReport ('export-'+[guid]::NewGuid().ToString('N')+'.json')
        $payload=@{mode=$Mode;indices=@($indices);pn=$pn;review_confirmed=$review;iso_class=$script:TsmControlGrade;iso_confirmed=$isoConfirmed;experimental_confirmed=[bool]$Experimental;attributes_confirmed=$attributesConfirmed;output=$destination;edits_path=$script:TsmControlEdits;evidence_keys=@($indices | ForEach-Object {$script:TsmControlRows[$_].evidence_key});effective_keys=@($indices | ForEach-Object {$script:TsmControlRows[$_].effective_key})} | ConvertTo-Json -Depth 4
        [IO.File]::WriteAllText($request,$payload,(New-Object Text.UTF8Encoding($false)))
        Invoke-WithBusy 'Export contrôle dimensionnel' {
            $python=Join-Path $script:TsmControlRoot 'CadBackend\runtime\python.exe'
            $exporter=Join-Path $script:TsmControlRoot 'Export-DraftingSelection.py'
            Invoke-TsmControlProcess -Executable $python -Arguments @($exporter,$script:TsmControlAudit,$request) -Stage 'Validation et export des cotes'
        }
        if($Mode -eq 'preview'){Invoke-Item -LiteralPath $destination}else{[void][Windows.Forms.MessageBox]::Show(('Export terminé : '+$destination),'Export contrôle')}
    } catch {
        Write-Log ('Drafting export: '+$_.Exception.Message) 'WARN'
        [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Export contrôle bloqué')
    } finally {
        if($request -and (Test-Path -LiteralPath $request)){Remove-Item -LiteralPath $request -Force}
        if($dialog){$dialog.Dispose()}
    }
}


# Corrections are local inspection data, never writes to the TopSolid drawing.
function Show-TsmControlEditDialog($r){
    $form=New-Object Windows.Forms.Form
    $form.Text=('Correction cote '+$r.marker);$form.StartPosition='CenterScreen';$form.Width=610;$form.Height=550
    $form.AutoScroll=$true
    $panel=New-Object Windows.Forms.TableLayoutPanel
    $panel.Dock='Fill';$panel.ColumnCount=2;$panel.RowCount=12;$panel.AutoScroll=$true
    [void]$panel.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle([Windows.Forms.SizeType]::Absolute,180)))
    [void]$panel.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle([Windows.Forms.SizeType]::Percent,100)))
    for($i=0;$i -lt 10;$i++){[void]$panel.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,33)))}
    [void]$panel.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,63)))
    [void]$panel.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,40)))
    $form.Controls.Add($panel)
    $fields=@{}
    $names=@('Nominal (mm / degrés)','Type','Tolérance basse','Tolérance haute','Ajustement (optionnel)','Commentaire contrôle','Valeur source','Nominal API (indicatif)','Méthode','Côté court angle (mm)')
    $comment=$r.PSObject.Properties['inspection_comment'];$api=$r.PSObject.Properties['native_nominal_mm'];if($r.type -eq 'angle'){$api=$r.PSObject.Properties['native_angle_deg']}
    $values=@([string]$r.nominal,[string]$r.type,[string]$r.lower,[string]$r.upper,'',$(if($comment){[string]$comment.Value}else{''}),[string]$r.label,$(if($api){[string]$api.Value}else{''}),'manual','')
    for($i=0;$i -lt $names.Count;$i++){
        $l=New-Object Windows.Forms.Label;$l.Text=$names[$i];$l.Dock='Fill';$panel.Controls.Add($l,0,$i)
        if($i -eq 1 -or $i -eq 4 -or $i -eq 8){
            $c=New-Object Windows.Forms.ComboBox;$c.DropDownStyle='DropDownList'
            if($i -eq 1){$c.Items.AddRange(@('linear','diameter','radius','chamfer','angle'));$c.SelectedItem=$values[$i];if($c.SelectedIndex -lt 0){$c.SelectedIndex=0}}
            elseif($i -eq 8){$c.Items.AddRange(@('manual','general-verified','edge-iso','radius-iso','angle-iso'));$c.SelectedItem=$(if($r.type -eq 'chamfer' -and $script:TsmControlGrade -ne 'off'){'edge-iso'}elseif($r.type -eq 'angle' -and $script:TsmControlGrade -ne 'off'){'angle-iso'}else{'manual'})}
            else{$c.Items.AddRange(@('','H7','h6','g6','u8','U8'));$c.SelectedIndex=0}
        }else{$c=New-Object Windows.Forms.TextBox;$c.Text=$values[$i];if($i -in @(6,7)){$c.ReadOnly=$true}}
        $c.Dock='Fill';$panel.Controls.Add($c,1,$i);$fields[$i]=$c
    }
    $confirm=New-Object Windows.Forms.CheckBox
    $confirm.Text='Je confirme le nominal, les limites ou ajustement, le type et l''unité (mm ou degrés) sur le plan original. Les corrections restent locales.'
    $confirm.Dock='Fill';$panel.Controls.Add($confirm,0,10);$panel.SetColumnSpan($confirm,2)
    $buttons=New-Object Windows.Forms.FlowLayoutPanel;$buttons.Dock='Fill';$buttons.FlowDirection='RightToLeft'
    $ok=New-Object Windows.Forms.Button;$ok.Text='Enregistrer';$ok.AutoSize=$true;$ok.Enabled=$false;$ok.DialogResult=[Windows.Forms.DialogResult]::OK
    $cancel=New-Object Windows.Forms.Button;$cancel.Text='Annuler';$cancel.DialogResult=[Windows.Forms.DialogResult]::Cancel
    $confirm.Add_CheckedChanged(({ $ok.Enabled=$confirm.Checked }).GetNewClosure())
    $buttons.Controls.Add($ok);$buttons.Controls.Add($cancel);$panel.Controls.Add($buttons,0,11);$panel.SetColumnSpan($buttons,2)
    $form.AcceptButton=$ok;$form.CancelButton=$cancel
    try{
        if($form.ShowDialog() -ne [Windows.Forms.DialogResult]::OK -or -not $confirm.Checked){return $null}
        $fit=[string]$fields[4].SelectedItem
        if(-not $fit -and $fields[8].SelectedItem -eq 'general-verified'){
            if([Windows.Forms.MessageBox]::Show('Confirmer sur cette cote du plan : aucune tolérance individuelle, cote non théorique et classe ISO applicable ?','Vérification ISO',[Windows.Forms.MessageBoxButtons]::YesNo) -ne [Windows.Forms.DialogResult]::Yes){return $null}
        }
        return @{mode=$(if($fit){'fit'}else{[string]$fields[8].SelectedItem});individual_tolerance_checked=$true;iso_class=$script:TsmControlGrade;shorter_side=$fields[9].Text;confirmed=$true;nominal=$fields[0].Text;type=[string]$fields[1].SelectedItem;unit=$(if($fields[1].SelectedItem -eq 'angle'){'°'}else{'mm'});lower=$fields[2].Text;upper=$fields[3].Text;fit_code=$fit;comment=$fields[5].Text}
    }finally{$form.Dispose()}
}

function Edit-TsmControlRows {
    param([ValidateSet('manual','reset')][string]$Action)
    if($script:UiBusyActive -or -not $script:TsmControlReport){return}
    $indices=@($script:TsmControlGrid.SelectedRows | Where-Object {$_.Visible} | ForEach-Object {[int]$_.Tag} | Sort-Object -Unique)
    if($indices.Count -eq 0){[void][Windows.Forms.MessageBox]::Show('Sélectionnez les cotes.','Correction');return}
    $changes=@();$request=$null;$audit=$script:TsmControlAudit
    try{
        if($Action -eq 'manual'){
            if($indices.Count -ne 1){throw 'Sélectionnez une seule cote pour la correction.'}
            $r=$script:TsmControlRows[$indices[0]]
            if($r.unit -and $r.unit -notin @('mm','°')){throw 'Unité non prise en charge.'}
            $edit=Show-TsmControlEditDialog $r
            if($null -eq $edit){return}
            $changes+=@(@{key=$r.evidence_key;edit=$edit})
        }else{
            if([Windows.Forms.MessageBox]::Show('Effacer les corrections locales pour les cotes sélectionnées ?','Corrections',[Windows.Forms.MessageBoxButtons]::YesNo) -ne [Windows.Forms.DialogResult]::Yes){return}
            foreach($i in $indices){$changes+=@(@{key=$script:TsmControlRows[$i].evidence_key;edit=$null})}
        }
        $request=Join-Path $script:TsmControlReport ('edit-'+[guid]::NewGuid().ToString('N')+'.json')
        [IO.File]::WriteAllText($request,(@{changes=@($changes)} | ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding($false)))
        Invoke-WithBusy 'Enregistrer corrections' {
            $python=Join-Path $script:TsmControlRoot 'CadBackend\runtime\python.exe'
            $converter=Join-Path $script:TsmControlRoot 'Build-DraftingControl.py'
            Invoke-TsmControlProcess -Executable $python -Arguments @($converter,$audit,'--edits',$script:TsmControlEdits,'--edit-request',$request) -Stage 'Validation des corrections'
        }
        Invoke-TsmControlAction -AuditPath $audit
    }catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Correction bloquée')}
    finally{if($request -and (Test-Path -LiteralPath $request)){Remove-Item -LiteralPath $request -Force}}
}

# Explicit association of a reviewed inspection snapshot with the selected CAM.
function Get-TsmDossierInspectionRequest($CamName){
    if(-not $script:TsmControlReport -or -not $script:TsmControlAudit){return $null}
    $indices=@(if($script:TsmControlScope.SelectedIndex -eq 0){foreach($row in $script:TsmControlGrid.Rows){[int]$row.Tag}}else{foreach($row in $script:TsmControlGrid.SelectedRows){if($row.Visible){[int]$row.Tag}}})
    $indices=@($indices | Sort-Object -Unique)
    if($indices.Count -eq 0){[void][Windows.Forms.MessageBox]::Show('Aucune cote selectionnee. Le dossier sera exporte sans controle.','Gamme de controle');return $null}
    $rows=@($indices | ForEach-Object {$script:TsmControlRows[$_]})
    $eligible=@($rows | Where-Object {$_.status -in @('limits-from-table-review','limits-from-native-review','limits-from-iso-proposal','limits-from-fit-review','limits-from-manual-review') -and $_.unit -eq 'mm' -and $_.type -in @('linear','diameter','radius','chamfer') -and (-not $_.PSObject.Properties['chamfer_angle'] -or $null -eq $_.chamfer_angle)})
    $iso=@($eligible | Where-Object {$_.status -eq 'limits-from-iso-proposal'})
    Add-Type -AssemblyName Microsoft.VisualBasic
    $pn=[Microsoft.VisualBasic.Interaction]::InputBox(('Joindre le plan de controle charge au dossier CAM ? Saisir le PN SPC, ou laisser vide pour exporter sans controle.'+"`r`nPlan : "+$rows[0].document),'Gamme de controle','')
    if([string]::IsNullOrWhiteSpace($pn)){return $null}
    $excluded=@($rows | Where-Object {$_.effective_key -notin @($eligible | ForEach-Object {$_.effective_key})} | ForEach-Object {$_.marker+' : '+$_.label+' ('+$_.status+')'})
    $msg=('CAM : '+$CamName+"`r`nPlan : "+$rows[0].document+"`r`nRevision : "+$rows[0].revision+"`r`nPN : "+$pn+"`r`n")+('{0} cotes CSV / controle, {1} CAP, {2} propositions ISO.' -f $rows.Count,$eligible.Count,$iso.Count)
    if($excluded.Count){$msg+="`r`nHors CAP :`r`n"+($excluded -join "`r`n")}
    $msg+="`r`nConfirmer le lien entre le CAM et le plan, la revision, les nominaux et toutes les limites. ISO : uniquement pour les cotes sans tolerance individuelle. Import SPC sur base de test. Continuer avec le controle ? Non = dossier sans controle."
    if([Windows.Forms.MessageBox]::Show($msg,'Gamme de controle',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning) -ne [Windows.Forms.DialogResult]::Yes){return $null}
    return @{audit=$script:TsmControlAudit;indices=$indices;pn=$pn;iso_class=$script:TsmControlGrade;iso_confirmed=($iso.Count -gt 0);review_confirmed=$true;edits_path=$script:TsmControlEdits;evidence_keys=@($rows | ForEach-Object {$_.evidence_key});effective_keys=@($rows | ForEach-Object {$_.effective_key});cap_keys=@($eligible | ForEach-Object {$_.effective_key})}
}
function New-TsmDossierInspection($Request,[string]$CamId,[string]$Root){
    if($null -eq $Request){return $null}
    $Request.cam_document_id=$CamId
    $tmp=Join-Path $script:TsmControlReport ('dossier-inspection-'+[guid]::NewGuid().ToString('N'))
    $reqFile=$tmp+'.request.json';$outFile=$tmp+'.json'
    $stage=Join-Path $Root ('.inspection-'+[guid]::NewGuid().ToString('N'))
    try{
        [IO.File]::WriteAllText($reqFile,($Request | ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding($false)))
        $python=Join-Path $script:TsmControlRoot 'CadBackend\runtime\python.exe'
        $builder=Join-Path $script:TsmControlRoot 'Build-DossierInspection.py'
        Invoke-TsmControlProcess -Executable $python -Arguments @($builder,$Request.audit,$reqFile,$outFile) -Stage 'Gamme de controle et CAP'
        $result=[IO.File]::ReadAllText($outFile) | ConvertFrom-Json
        if($result.schema -cne 'tsm-dossier-inspection/1' -or $result.cam_document_id -cne $CamId){throw 'Identite du dossier de controle invalide.'}
        [void][IO.Directory]::CreateDirectory($stage)
        [IO.File]::WriteAllBytes((Join-Path $stage 'Controle-cotes.csv'),[Convert]::FromBase64String($result.csv_b64))
        if($result.cap_b64){[IO.File]::WriteAllBytes((Join-Path $stage 'Controle-SPC.cap'),[Convert]::FromBase64String($result.cap_b64))}
        [IO.File]::Copy($outFile,(Join-Path $stage 'Inspection-plan.json'),$false)
        [IO.Directory]::Move($stage,(Join-Path $Root 'Inspection'))
        return $result
    }finally{foreach($file in @($reqFile,$outFile)){if(Test-Path -LiteralPath $file){Remove-Item -LiteralPath $file -Force}};if(Test-Path -LiteralPath $stage){[IO.Directory]::Delete($stage,$true)}}
}
