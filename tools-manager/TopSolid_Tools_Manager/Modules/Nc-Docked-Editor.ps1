# Integrated Siemens NC operation editor for Windows PowerShell 5.1 / WinForms.
# Machine .MPF sources are read-only. Optional edits exist only in an in-memory draft.
$script:NcDockDrafts = @{}
$script:NcDockState = $null
$script:NcDockCache = @{}

function Get-NcDockOperationSource {
    param($NcRow)
    if ($null -eq $NcRow) { return $null }
    $file = [string]$NcRow.File
    $start = 0
    $end = 0
    if ($NcRow.PSObject.Properties['SourceStartLine']) { $start = [int]$NcRow.SourceStartLine }
    if ($NcRow.PSObject.Properties['SourceEndLine']) { $end = [int]$NcRow.SourceEndLine }
    $code = ''
    $verified = $false
    $whole = ''
    if ($file -and (Test-Path -LiteralPath $file -PathType Leaf)) {
        $item = Get-Item -LiteralPath $file -ErrorAction Stop
        if ($item.Length -gt 12582912) { throw 'NC file exceeds the 12 MB inline viewer limit.' }
        $key = $item.FullName.ToLowerInvariant()
        $stamp = '{0}|{1}' -f $item.Length,$item.LastWriteTimeUtc.Ticks
        if ($script:NcDockCache.ContainsKey($key) -and $script:NcDockCache[$key].Stamp -eq $stamp) {
            $whole = $script:NcDockCache[$key].Text
        } else {
            $whole = Read-NcFileText $item.FullName
            # Keep only the latest opened file to bound memory use.
            $script:NcDockCache = @{}
            $script:NcDockCache[$key] = [pscustomobject]@{ Stamp=$stamp;Text=$whole }
        }
        $lines = @($whole -split "`r?`n")
        if ($start -ge 1 -and $end -ge $start -and $end -le $lines.Count) {
            $head = [string]$lines[$start-1]
            # Only trust a stored WPD range if its beginning still matches the operation.
            $expected = [string]$NcRow.Operation
            $isGroup = $head -match '(?i)GROUP_BEGIN\s*\('
            if ((-not $isGroup) -or (-not $expected) -or $head.Contains(('"'+$expected+'"'))) {
                $code = (@($lines[($start-1)..($end-1)]) -join "`r`n")
                $verified = $true
            }
        }
        $file = $item.FullName
    }
    if (-not $verified) {
        # The classic NC parser and old snapshots do not have guaranteed source ranges.
        # Show their captured NC block but never guess a physical source line.
        $detail = [string]$NcRow.Details
        $block = [regex]::Match($detail,'(?s)\bNC BLOCK\r?\n[-]+\r?\n(?<code>.*)$')
        if ($block.Success) { $code = $block.Groups['code'].Value.TrimEnd() }
        elseif ($whole) { $code = $whole }
        else { $code = 'Source code not available for this operation.' }
        $start = 0; $end = 0
    }
    return [pscustomobject]@{
        Path=$file;Program=[string]$NcRow.Program;Operation=[string]$NcRow.Operation
        StartLine=$start;EndLine=$end;Verified=$verified;Text=$code;WholeText=$whole
        Details=[string]$NcRow.Details
    }
}

function Get-NcDockOperationKey {
    param($Source)
    if ($null -eq $Source) { return '' }
    return ('{0}|{1}|{2}|{3}' -f $Source.Path,$Source.StartLine,$Source.EndLine,$Source.Program).ToLowerInvariant()
}

function Set-NcDockTextView {
    $s = $script:NcDockState
    if ($null -eq $s -or $null -eq $s.Source) { return }
    $s.Updating = $true
    try {
        $full = [bool]$s.FullFile.Checked
        $s.Editor.ReadOnly = $full -or (-not [bool]$s.EditDraft.Checked)
        $s.EditDraft.Enabled = (-not $full) -and [bool]$s.Source.Verified
        $s.ResetButton.Enabled = -not $full
        $s.Editor.Text = if ($full) { [string]$s.Source.WholeText } elseif ($script:NcDockDrafts.ContainsKey($s.Key)) { [string]$script:NcDockDrafts[$s.Key] } else { [string]$s.Source.Text }
        $s.Editor.BackColor = if ($s.Editor.ReadOnly) { [Drawing.Color]::White } else { [Drawing.Color]::FromArgb(255,252,238) }
        if ($full -and $s.Source.Verified -and $s.Source.StartLine -gt 0) {
            $offset = $s.Editor.GetFirstCharIndexFromLine($s.Source.StartLine - 1)
            if ($offset -ge 0) {
                $s.Editor.Select($offset,0)
                $s.Editor.ScrollToCaret()
            }
        } else {
            $s.Editor.SelectionStart = 0
            $s.Editor.SelectionLength = 0
            $s.Editor.ScrollToCaret()
        }
        $where = if ($s.Source.Verified) { 'lines {0}-{1}' -f $s.Source.StartLine,$s.Source.EndLine } else { 'captured block; source line unknown' }
        $draft = if ($script:NcDockDrafts.ContainsKey($s.Key)) { ' | unsaved draft' } else { '' }
        $s.Status.Text = ('{0} | {1} | {2}{3}' -f [IO.Path]::GetFileName($s.Source.Path),$where,$(if($full){'Full source - read only'}else{'Operation - source protected'}),$draft)
    } finally { $s.Updating = $false }
}

function Show-NcDockOperation {
    param($Tag,[bool]$FocusEditor = $false)
    $s = $script:NcDockState
    if ($null -eq $s -or $null -eq $Tag -or $null -eq $Tag.Nc) { return }
    if ($null -ne $script:NcDockOuter) { $script:NcDockOuter.Panel2Collapsed = $false }
    $source = Get-NcDockOperationSource $Tag.Nc
    if ($null -eq $source) { return }
    $key = Get-NcDockOperationKey $source
    $same = [string]::Equals($key,$s.Key,[StringComparison]::Ordinal)
    if (-not $same) {
        $s.Key = $key
        $s.Source = $source
        $s.FullFile.Checked = $false
        $s.EditDraft.Checked = $false
    }
    $s.Header.Text = ('{0} | {1} | T{2} | D{3}' -f $source.Program,$source.Operation,$Tag.Nc.ActiveTool,$Tag.Nc.NcDCode)
    # Metadata at the top, real source block in the editor below (not duplicated).
    $s.Summary.Text = ([regex]::Split([string]$source.Details,'(?im)^NC BLOCK\s*$')[0]).TrimEnd()
    if ($null -ne $Tag.Sync -and $null -ne $Tag.Sync.Match) {
        $m=$Tag.Sync.Match
        $s.Summary.Text += ("`r`n`r`nTOPSOLID MATCH`r`nName: {0}`r`nPart: {1}`r`nPDM: {2}" -f $m.Name,$m.PartNumber,$m.PdmId)
    }
    if (-not $same) { Set-NcDockTextView }
    if ($FocusEditor) { $s.Editor.Focus() }
}

function Show-NcDockFullFile {
    param([string]$Path)
    $s=$script:NcDockState
    if ($null -eq $s -or -not $Path) { return }
    $stub=[pscustomobject]@{File=$Path;Program='SOURCE';Operation=[IO.Path]::GetFileName($Path);Details='Full Siemens source';ActiveTool='';NcDCode=''}
    Show-NcDockOperation ([pscustomobject]@{Nc=$stub;Sync=$null}) $false
    $s.FullFile.Checked = $true
    Set-NcDockTextView
}

function Initialize-NcDockEditor {
    param([System.Windows.Forms.Control]$Parent)
    $layout = New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill'; $layout.RowCount=5; $layout.ColumnCount=1
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,30)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,43)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,92)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,30)))
    $Parent.Controls.Add($layout)
    $header = New-Object Windows.Forms.Label
    $header.Dock='Fill';$header.TextAlign='MiddleLeft';$header.AutoEllipsis=$true
    $header.Font=New-Object Drawing.Font('Segoe UI',9,[Drawing.FontStyle]::Bold)
    $header.Padding=New-Object Windows.Forms.Padding(5,0,2,0)
    $header.Text='NC operation - select a row to preview'
    $layout.Controls.Add($header,0,0)
    $bar=New-Object Windows.Forms.FlowLayoutPanel
    $bar.Dock='Fill';$bar.WrapContents=$false;$bar.AutoScroll=$true
    $layout.Controls.Add($bar,0,1)
    $whole=New-Object Windows.Forms.CheckBox
    $whole.Text='Full file';$whole.AutoSize=$true;$whole.Margin=New-Object Windows.Forms.Padding(4,9,4,0)
    $bar.Controls.Add($whole)
    $edit=New-Object Windows.Forms.CheckBox
    $edit.Text='Edit draft';$edit.AutoSize=$true;$edit.Enabled=$false
    $edit.Margin=New-Object Windows.Forms.Padding(4,9,4,0)
    $bar.Controls.Add($edit)
    $copy=New-Object Windows.Forms.Button
    $copy.Text='Copy';$copy.AutoSize=$true;$bar.Controls.Add($copy)
    $save=New-Object Windows.Forms.Button
    $save.Text='Save draft .txt...';$save.AutoSize=$true;$bar.Controls.Add($save)
    $reset=New-Object Windows.Forms.Button
    $reset.Text='Reset draft';$reset.AutoSize=$true;$bar.Controls.Add($reset)
    $find=New-Object Windows.Forms.TextBox
    $find.Width=100;$bar.Controls.Add($find)
    $search=New-Object Windows.Forms.Button
    $search.Text='Find';$search.AutoSize=$true;$bar.Controls.Add($search)

    $summary=New-Object Windows.Forms.TextBox
    $summary.Dock='Fill';$summary.Multiline=$true;$summary.ReadOnly=$true
    $summary.ScrollBars='Vertical';$summary.WordWrap=$false
    $summary.Font=New-Object Drawing.Font('Consolas',8)
    $summary.Text='Select an NC operation to see its code without searching.'
    $layout.Controls.Add($summary,0,2)
    $editor=New-Object Windows.Forms.RichTextBox
    $editor.Dock='Fill';$editor.Multiline=$true;$editor.ReadOnly=$true
    $editor.WordWrap=$false;$editor.ScrollBars='Both';$editor.DetectUrls=$false
    $editor.HideSelection=$false;$editor.Font=New-Object Drawing.Font('Consolas',9)
    $layout.Controls.Add($editor,0,3)
    $status=New-Object Windows.Forms.Label
    $status.Dock='Fill';$status.TextAlign='MiddleLeft';$status.AutoEllipsis=$true
    $status.Text='Read-only original MPF; edits are an in-memory draft only.'
    $layout.Controls.Add($status,0,4)

    $script:NcDockState=[pscustomobject]@{
        Editor=$editor;Header=$header;Summary=$summary;Status=$status
        FullFile=$whole;EditDraft=$edit;ResetButton=$reset;Search=$find
        Source=$null;Key='';Updating=$false
    }
    $whole.Add_CheckedChanged({ Set-NcDockTextView })
    $edit.Add_CheckedChanged({
        if ($null -ne $script:NcDockState.Source) { Set-NcDockTextView }
    })
    $editor.Add_TextChanged({
        $s=$script:NcDockState
        if ($null -eq $s -or $s.Updating -or $null -eq $s.Source -or $s.FullFile.Checked -or (-not $s.EditDraft.Checked)) { return }
        $script:NcDockDrafts[$s.Key]=[string]$s.Editor.Text
        $s.Status.Text = 'Editing DRAFT in memory only - original NC unchanged'
    })
    $copy.Add_Click({
        if ($null -ne $script:NcDockState.Source) { [Windows.Forms.Clipboard]::SetText([string]$script:NcDockState.Editor.Text) }
    })
    $reset.Add_Click({
        $s=$script:NcDockState
        if ($null -eq $s.Source) { return }
        if ($script:NcDockDrafts.ContainsKey($s.Key)) { $script:NcDockDrafts.Remove($s.Key) }
        Set-NcDockTextView
    })
    $search.Add_Click({
        $s=$script:NcDockState
        if ($null -eq $s.Source -or (-not $s.Search.Text)) { return }
        $text=[string]$s.Editor.Text
        $from=[Math]::Min($text.Length, $s.Editor.SelectionStart + $s.Editor.SelectionLength)
        $hit=$text.IndexOf([string]$s.Search.Text,$from,[StringComparison]::OrdinalIgnoreCase)
        if ($hit -lt 0) { $hit=$text.IndexOf([string]$s.Search.Text,0,[StringComparison]::OrdinalIgnoreCase) }
        if ($hit -lt 0) { $s.Status.Text='No match for '+$s.Search.Text;return }
        $s.Editor.Select($hit,$s.Search.Text.Length);$s.Editor.ScrollToCaret();$s.Editor.Focus()
    })
    $save.Add_Click({
        $s=$script:NcDockState
        if ($null -eq $s.Source) { return }
        if ($s.FullFile.Checked) { [Windows.Forms.MessageBox]::Show('Only operation draft blocks may be saved as a review .txt.','NC draft') | Out-Null;return }
        $dlg=New-Object Windows.Forms.SaveFileDialog
        $dlg.Title='Save NC operation engineering draft (text only)'
        $dlg.Filter='Text review (*.txt)|*.txt'
        $dlg.DefaultExt='txt';$dlg.AddExtension=$true
        $dlg.FileName='NC-draft-'+($s.Source.Program -replace '[^A-Za-z0-9_-]','_')+'.txt'
        if ($dlg.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }
        if ([IO.Path]::GetExtension($dlg.FileName).ToLowerInvariant() -ne '.txt') {
            [Windows.Forms.MessageBox]::Show('Save drafts as .txt, never as .MPF.','NC draft') | Out-Null
            return
        }
        $srcFolder=if($s.Source.Path){[IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($s.Source.Path))}else{''}
        if ($srcFolder -and [string]::Equals([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($dlg.FileName)),$srcFolder,[StringComparison]::OrdinalIgnoreCase)) {
            [Windows.Forms.MessageBox]::Show('Choose a folder outside the source WPD directory.','NC draft') | Out-Null
            return
        }
        $review = '; ENGINEERING DRAFT - NOT A VERIFIED NC PROGRAM' + "`r`n" + '; Original NC unchanged: ' + $s.Source.Path + "`r`n" +
            '; Operation: ' + $s.Source.Program + ' - ' + $s.Source.Operation + "`r`n`r`n" + [string]$s.Editor.Text
        [IO.File]::WriteAllText($dlg.FileName,$review,[Text.Encoding]::UTF8)
        $s.Status.Text='Draft .txt saved separately; NC source unchanged.'
    })
}
