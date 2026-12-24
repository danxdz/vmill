# Recovery v9.19.13: read-only local workbook discovery.
# A template is eligible only when a real {{tool.*}} or {{operation.*}}
# placeholder appears on a worksheet. Standard export requires no template.
function Get-TsmExcelTemplateChoices {
    param([string]$Directory)
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) { return @() }
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    foreach ($file in @(Get-ChildItem -LiteralPath $Directory -Filter '*.xlsx' -File | Sort-Object Name)) {
        if ($file.Name.StartsWith('~$')) { continue }
        $archive = $null
        try {
            $archive = [IO.Compression.ZipFile]::OpenRead($file.FullName)
            # Interpret actual worksheet cells (including shared-string Excel files).
            # A help-sheet containing placeholder examples is not enough.
            $mainNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
            $shared = @()
            $stringXml = Get-TsmTemplateXml $archive 'xl/sharedStrings.xml'
            if ($null -ne $stringXml) {
                foreach ($si in @($stringXml.DocumentElement.ChildNodes)) {
                    $segments = @($si.GetElementsByTagName('t',$mainNs) | ForEach-Object { [string]$_.InnerText })
                    $shared += ($segments -join '')
                }
            }
            $eligible = $false
            foreach ($entry in @($archive.Entries)) {
                if ($entry.FullName -notmatch '^xl/worksheets/sheet[0-9]+\.xml$') { continue }
                $worksheet = Get-TsmTemplateXml $archive $entry.FullName
                foreach ($cell in @($worksheet.GetElementsByTagName('c',$mainNs))) {
                    $value = Get-TsmTemplateCellText $cell $shared $mainNs
                    if ($value -match '\{\{(?:tool|operation)\.[a-z_]+\}\}') {
                        $eligible = $true
                        break
                    }
                }
                if ($eligible) { break }
            }
            if ($eligible) {
                [pscustomobject]@{
                    Name = ([IO.Path]::GetFileNameWithoutExtension($file.Name) -replace '_',' ')
                    Path = $file.FullName
                }
            }
        } catch {
            Write-Warning ('Ignored invalid Excel template {0}: {1}' -f $file.Name,$_.Exception.Message)
        } finally {
            if ($null -ne $archive) { $archive.Dispose() }
        }
    }
}

# Inventory every actual .xlsx in Templates, not just hard-coded layouts.
# Unusable files remain visible with an explicit status and cannot be exported.
function Get-TsmExcelWorkbookInventory {
    param([string]$Directory)
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) { return @() }
    $compatible=@{}
    foreach($entry in @(Get-TsmExcelTemplateChoices $Directory)) {
        $compatible[[string]$entry.Path]=$true
    }
    foreach($file in @(Get-ChildItem -LiteralPath $Directory -Filter '*.xlsx' -File | Sort-Object Name)) {
        if($file.Name.StartsWith('~$')){continue}
        $valid=$compatible.ContainsKey([string]$file.FullName)
        [pscustomobject]@{
            Name=$(if($valid){$file.Name}else{$file.Name+'  [not a report template]'})
            Path=$file.FullName
            Compatible=$valid
        }
    }
}
