# Portable Siemens NC source viewer. Windows PowerShell 5.1 / WinForms only.
# No NC write or modification operation is provided.
function Get-NcViewerFiles {
    param($Package, [object[]]$Rows, [string]$PreferredPath = '')
    $paths = New-Object 'System.Collections.Generic.List[string]'
    $seen = @{}
    if ($PreferredPath) { [void]$paths.Add($PreferredPath) }
    if ($null -ne $Package) {
        foreach ($prop in @('Channel1File','Channel2File','SetupFile','ToolFile','AdaptFile','IndexFile')) {
            if ($Package.PSObject.Properties[$prop]) {
                $value = [string]$Package.$prop
                if ($value) { [void]$paths.Add($value) }
            }
        }
    }
    foreach ($row in @($Rows)) {
        if ($null -ne $row -and $row.PSObject.Properties['File'] -and $row.File) {
            [void]$paths.Add([string]$row.File)
        }
    }
    foreach ($path in $paths) {
        if ($path -and (Test-Path -LiteralPath $path -PathType Leaf)) {
            $full = [IO.Path]::GetFullPath($path)
            $key = $full.ToLowerInvariant()
            if (-not $seen.ContainsKey($key)) {
                $seen[$key] = $true
                [pscustomobject]@{ Name = [IO.Path]::GetFileName($full); Path = $full }
            }
        }
    }
}

function Get-NcViewerDefaultPath {
    param($SelectedTag, $Package)
    if ($null -ne $SelectedTag -and $null -ne $SelectedTag.Nc) {
        $file = [string]$SelectedTag.Nc.File
        if ($file -and (Test-Path -LiteralPath $file -PathType Leaf)) { return [IO.Path]::GetFullPath($file) }
    }
    if ($null -ne $Package) {
        foreach ($prop in @('Channel1File','Channel2File','SetupFile','ToolFile')) {
            $file = [string]$Package.$prop
            if ($file -and (Test-Path -LiteralPath $file -PathType Leaf)) { return [IO.Path]::GetFullPath($file) }
        }
    }
    return ''
}

function Open-NcViewerFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "NC file not found: $Path" }
    $file = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($file.Length -gt 12582912) { throw 'This NC file exceeds the 12 MB viewer limit. Use Open in Notepad or an external editor.' }
    $state = $script:NcViewer
    $text = Read-NcFileText $file.FullName
    $state.Path = $file.FullName
    $state.Editor.Text = $text
    $state.Editor.SelectionStart = 0
    $state.Editor.SelectionLength = 0
    $state.Editor.ScrollToCaret()
    $state.Form.Text = 'NC source (read-only) - ' + $file.Name
    Update-NcViewerStatus
    $state.Gutter.Invalidate()
}

function Update-NcViewerStatus {
    $state = $script:NcViewer
    if ($null -eq $state) { return }
    $lineIndex = $state.Editor.GetLineFromCharIndex($state.Editor.SelectionStart)
    $lines = [Math]::Max(1,$state.Editor.Lines.Length)
    $state.Status.Text = ('Line {0} / {1}  |  {2}  |  Read only' -f ($lineIndex+1),$lines,$state.Path)
}

function Find-NcViewerNext {
    $state = $script:NcViewer
    if ($null -eq $state) { return }
    $needle = [string]$state.Search.Text
    if ([string]::IsNullOrEmpty($needle)) { return }
    $text = [string]$state.Editor.Text
    $from = [Math]::Min($text.Length,$state.Editor.SelectionStart + $state.Editor.SelectionLength)
    $pos = $text.IndexOf($needle,$from,[StringComparison]::OrdinalIgnoreCase)
    if ($pos -lt 0 -and $from -gt 0) { $pos = $text.IndexOf($needle,0,[StringComparison]::OrdinalIgnoreCase) }
    if ($pos -lt 0) { $state.Status.Text = 'Not found: ' + $needle; return }
    $state.Editor.Select($pos,$needle.Length)
    $state.Editor.ScrollToCaret()
    $state.Editor.Focus()
    $state.Gutter.Invalidate()
}

function Go-ToNcViewerLine {
    $state = $script:NcViewer
    if ($null -eq $state) { return }
    $wanted = 0
    if (-not [int]::TryParse([string]$state.GoLine.Text,[ref]$wanted)) { return }
    $wanted = [Math]::Max(1,[Math]::Min($wanted,[Math]::Max(1,$state.Editor.Lines.Length)))
    $offset = $state.Editor.GetFirstCharIndexFromLine($wanted-1)
    if ($offset -lt 0) { return }
    $state.Editor.Select($offset,0)
    $state.Editor.ScrollToCaret()
    $state.Editor.Focus()
    $state.Gutter.Invalidate()
}

function Start-NcViewerExternal {
    param([string]$Path,[string]$EditorExe = 'notepad.exe')
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw 'NC file is missing.' }
    if (-not $EditorExe) { $EditorExe = 'notepad.exe' }
    if ($EditorExe -ne 'notepad.exe' -and (-not (Test-Path -LiteralPath $EditorExe -PathType Leaf) -or
        [IO.Path]::GetExtension($EditorExe).ToLowerInvariant() -ne '.exe')) { throw 'Choose a valid editor .exe file.' }
    # External editors can write to files. Give them a read-only COPY, never the live machine program.
    $copyDir = Join-Path ([IO.Path]::GetTempPath()) 'TopSolidToolsManager-NC-ReadOnly'
    [void][IO.Directory]::CreateDirectory($copyDir)
    $copy = Join-Path $copyDir (([guid]::NewGuid().ToString('N')) + '-' + [IO.Path]::GetFileName($Path))
    [IO.File]::Copy($Path,$copy,$false)
    [IO.File]::SetAttributes($copy,[IO.FileAttributes]::ReadOnly)
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $EditorExe
    $start.Arguments = '"' + $copy + '"'
    $start.UseShellExecute = $false
    [void][System.Diagnostics.Process]::Start($start)
}

function Show-NcSourceViewer {
    param([string]$PreferredPath = '', $Package, [object[]]$Rows, [string]$NcFolder = '')
    $choices = @(Get-NcViewerFiles $Package $Rows $PreferredPath)
    $file = if ($choices.Count -gt 0) { $choices[0].Path } else { '' }
    if (-not $file) {
        $dialog = New-Object System.Windows.Forms.OpenFileDialog
        $dialog.Title = 'Choose NC source to view (read-only)'
        $dialog.Filter = 'NC source (*.mpf;*.spf;*.nc;*.txt;*.ini)|*.mpf;*.spf;*.nc;*.txt;*.ini|All files (*.*)|*.*'
        if ($NcFolder -and (Test-Path -LiteralPath $NcFolder -PathType Container)) { $dialog.InitialDirectory = $NcFolder }
        if ($dialog.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }
        $file = $dialog.FileName
        $choices = @([pscustomobject]@{ Name=[IO.Path]::GetFileName($file);Path=$file })
    }
    $win = New-Object Windows.Forms.Form
    $win.Text = 'NC source (read-only)'
    $win.StartPosition = 'CenterParent'
    $win.Size = New-Object Drawing.Size(1090,740)
    $win.MinimumSize = New-Object Drawing.Size(680,390)
    $win.Font = New-Object Drawing.Font('Segoe UI',9)
    $win.KeyPreview = $true

    $layout = New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock = 'Fill'; $layout.RowCount = 3; $layout.ColumnCount = 1
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,47)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,29)))
    $win.Controls.Add($layout)

    $bar = New-Object Windows.Forms.FlowLayoutPanel
    $bar.Dock = 'Fill'; $bar.WrapContents = $false; $bar.AutoScroll = $true
    $bar.Padding = New-Object Windows.Forms.Padding(5,7,3,2)
    $layout.Controls.Add($bar,0,0)
    $files = New-Object Windows.Forms.ComboBox
    $files.DropDownStyle = 'DropDownList'; $files.Width = 160; $files.DisplayMember = 'Name'
    foreach ($item in $choices) { [void]$files.Items.Add($item) }
    if ($files.Items.Count -gt 0) { $files.SelectedIndex = 0 }
    $bar.Controls.Add($files)
    $search = New-Object Windows.Forms.TextBox
    $search.Width = 160; $bar.Controls.Add($search)
    $find = New-Object Windows.Forms.Button
    $find.Text = 'Find next'; $find.AutoSize = $true; $bar.Controls.Add($find)
    $goto = New-Object Windows.Forms.TextBox
    $goto.Width = 48; $bar.Controls.Add($goto)
    $gotoButton = New-Object Windows.Forms.Button
    $gotoButton.Text = 'Go to line'; $gotoButton.AutoSize = $true; $bar.Controls.Add($gotoButton)
    $note = New-Object Windows.Forms.Button
    $note.Text = 'Notepad (copy)'; $note.AutoSize = $true; $bar.Controls.Add($note)
    $external = New-Object Windows.Forms.Button
    $external.Text = 'External editor (copy)...'; $external.AutoSize = $true; $bar.Controls.Add($external)
    $browse = New-Object Windows.Forms.Button
    $browse.Text = 'Open file...'; $browse.AutoSize = $true; $bar.Controls.Add($browse)

    $hostPanel = New-Object Windows.Forms.Panel
    $hostPanel.Dock = 'Fill'; $layout.Controls.Add($hostPanel,0,1)
    $gutter = New-Object Windows.Forms.Panel
    $gutter.Dock = 'Left'; $gutter.Width = 56
    $gutter.BackColor = [Drawing.Color]::FromArgb(240,243,246)
    $editor = New-Object Windows.Forms.RichTextBox
    $editor.Dock = 'Fill'; $editor.Multiline = $true; $editor.ReadOnly = $true
    $editor.WordWrap = $false; $editor.ScrollBars = 'Both'; $editor.BorderStyle = 'None'
    $editor.HideSelection = $false; $editor.DetectUrls = $false; $editor.MaxLength = 0
    $editor.Font = New-Object Drawing.Font('Consolas',10)
    $editor.BackColor = [Drawing.Color]::White
    $hostPanel.Controls.Add($editor); $hostPanel.Controls.Add($gutter)
    $status = New-Object Windows.Forms.Label
    $status.Dock = 'Fill'; $status.TextAlign = 'MiddleLeft'; $status.AutoEllipsis = $true
    $status.Padding = New-Object Windows.Forms.Padding(8,0,0,0)
    $layout.Controls.Add($status,0,2)

    $script:NcViewer = [pscustomobject]@{
        Form=$win; Editor=$editor; Search=$search; GoLine=$goto; Status=$status
        Gutter=$gutter; Files=$files; Path=''; LastOpenedEditor=''
    }
    $gutter.Add_Paint({
        param($sender,$e)
        $v = $script:NcViewer
        if ($null -eq $v) { return }
        $box = $v.Editor
        $font = $box.Font
        $first = $box.GetLineFromCharIndex($box.GetCharIndexFromPosition((New-Object Drawing.Point(0,0))))
        $last = [Math]::Min($box.Lines.Length-1,$first + [int]([Math]::Ceiling($box.ClientSize.Height / [Math]::Max(1,$font.Height))) + 2)
        for ($i=$first; $i -le $last; $i++) {
            $index = $box.GetFirstCharIndexFromLine($i)
            if ($index -lt 0) { continue }
            $y = $box.GetPositionFromCharIndex($index).Y
            $e.Graphics.DrawString(([string]($i+1)),$font,[Drawing.Brushes]::DimGray,(46-([string]($i+1)).Length*8),$y)
        }
    })
    $editor.Add_VScroll({ $script:NcViewer.Gutter.Invalidate() })
    $editor.Add_MouseWheel({ $script:NcViewer.Gutter.Invalidate() })
    $editor.Add_Resize({ $script:NcViewer.Gutter.Invalidate() })
    $editor.Add_SelectionChanged({ Update-NcViewerStatus; $script:NcViewer.Gutter.Invalidate() })
    $find.Add_Click({ Find-NcViewerNext })
    $search.Add_KeyDown({ param($sender,$e); if ($e.KeyCode -eq [Windows.Forms.Keys]::Enter) { $e.SuppressKeyPress=$true; Find-NcViewerNext } })
    $gotoButton.Add_Click({ Go-ToNcViewerLine })
    $goto.Add_KeyDown({ param($sender,$e); if ($e.KeyCode -eq [Windows.Forms.Keys]::Enter) { $e.SuppressKeyPress=$true; Go-ToNcViewerLine } })
    $note.Add_Click({
        try { Start-NcViewerExternal $script:NcViewer.Path }
        catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'External NC editor') | Out-Null }
    })
    $external.Add_Click({
        $choose = New-Object Windows.Forms.OpenFileDialog
        $choose.Title = 'Select your preferred editor executable'
        $choose.Filter = 'Applications (*.exe)|*.exe'
        if ($script:ExternalNcEditor -and (Test-Path -LiteralPath $script:ExternalNcEditor)) {
            $choose.FileName = $script:ExternalNcEditor
        }
        if ($choose.ShowDialog($script:NcViewer.Form) -eq [Windows.Forms.DialogResult]::OK) {
            try {
                Start-NcViewerExternal $script:NcViewer.Path $choose.FileName
                $script:ExternalNcEditor = $choose.FileName
            } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'External NC editor') | Out-Null }
        }
    })
    $files.Add_SelectedIndexChanged({
        if ($null -eq $script:NcViewer -or $null -eq $script:NcViewer.Files.SelectedItem) { return }
        try { Open-NcViewerFile ([string]$script:NcViewer.Files.SelectedItem.Path) }
        catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'NC source') | Out-Null }
    })
    $browse.Add_Click({
        $choose = New-Object Windows.Forms.OpenFileDialog
        $choose.Title = 'Open NC text (read-only)'
        $choose.Filter = 'NC files (*.mpf;*.spf;*.nc;*.txt;*.ini)|*.mpf;*.spf;*.nc;*.txt;*.ini|All files (*.*)|*.*'
        if ($script:NcViewer.Path) { $choose.InitialDirectory = [IO.Path]::GetDirectoryName($script:NcViewer.Path) }
        if ($choose.ShowDialog($script:NcViewer.Form) -eq [Windows.Forms.DialogResult]::OK) {
            $target = [IO.Path]::GetFullPath($choose.FileName)
            $found = -1
            for ($n=0; $n -lt $script:NcViewer.Files.Items.Count; $n++) {
                if ([string]::Equals([string]$script:NcViewer.Files.Items[$n].Path,$target,[StringComparison]::OrdinalIgnoreCase)) {
                    $found = $n; break
                }
            }
            if ($found -lt 0) {
                $found = $script:NcViewer.Files.Items.Add([pscustomobject]@{ Name=[IO.Path]::GetFileName($target);Path=$target })
            }
            if ($script:NcViewer.Files.SelectedIndex -ne $found) { $script:NcViewer.Files.SelectedIndex = $found }
            else { try { Open-NcViewerFile $target } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'NC source') | Out-Null } }
        }
    })
    $win.Add_KeyDown({
        param($sender,$e)
        if ($e.Control -and $e.KeyCode -eq [Windows.Forms.Keys]::F) { $e.SuppressKeyPress = $true; $script:NcViewer.Search.Focus() }
        if ($e.KeyCode -eq [Windows.Forms.Keys]::F3) { $e.SuppressKeyPress = $true; Find-NcViewerNext }
    })
    try {
        Open-NcViewerFile $file
        [void]$win.ShowDialog($form)
    } finally {
        $script:NcViewer = $null
        $win.Dispose()
    }
}
