# Browser Excel export uses the existing template engine once, then swaps only generated PNGs.
function Get-TsmWorkshopTemplatePath {
    param($Selected)
    if($Selected -and $Selected.Path -and $Selected.Compatible -and (Test-Path -LiteralPath ([string]$Selected.Path) -PathType Leaf)){return [string]$Selected.Path}
    $fallback=Join-Path $PSScriptRoot '..\Templates\TopSolid_Modele_Atelier_Pro_v5_3.xlsx'
    if(-not (Test-Path -LiteralPath $fallback -PathType Leaf)){throw 'Atelier Pro v5.3 template is missing.'}
    return [IO.Path]::GetFullPath($fallback)
}
function New-TsmWorkshopExcelBundle {
    param([string]$TemplatePath,[string]$OutputPath,$Data,[array]$ToolRows,[array]$OperationRows,[string]$ImageRoot,[string]$RunId)
    if($RunId -notmatch '^[0-9a-f]{32}$'){throw 'Invalid workshop run ID.'}
    if(Test-Path -LiteralPath $OutputPath){throw 'Refusing to overwrite workbook.'}
    $map=New-Object 'System.Collections.Generic.List[object]'
    # Reserve image slots even if the native PDM preview was unavailable.
    $placeholder=Join-Path $ImageRoot 'thumbs/workshop-no-preview.png'
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $placeholder))
    if(-not (Test-Path -LiteralPath $placeholder -PathType Leaf)){[IO.File]::WriteAllBytes($placeholder,[Convert]::FromBase64String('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'))}
    try{[void](Export-TsmExcelTemplate -TemplatePath $TemplatePath -OutputPath $OutputPath -Data $Data -ToolRows $ToolRows -OperationRows $OperationRows -ImageRoot $ImageRoot -WorkshopImageMap $map)}
    catch{if(Test-Path -LiteralPath $OutputPath){Remove-Item -LiteralPath $OutputPath -Force};throw}
    $zip=[IO.Compression.ZipFile]::OpenRead($OutputPath)
    $parts=New-Object 'System.Collections.Generic.List[object]';$total=[long]0
    try{
        foreach($entry in $zip.Entries){
            if($entry.FullName.EndsWith('/')){continue}
            $total+=$entry.Length
            if($total -gt 32MB -or $parts.Count -ge 4000){throw 'Workbook exceeds offline HTML embedding limit. The Excel file is still available.'}
            $ms=New-Object IO.MemoryStream;$stream=$entry.Open()
            try{$stream.CopyTo($ms);[void]$parts.Add([ordered]@{name=$entry.FullName;b64=[Convert]::ToBase64String($ms.ToArray())})}finally{$stream.Dispose();$ms.Dispose()}
        }
    }finally{$zip.Dispose()}
    return [ordered]@{schema='tsm-workshop-xlsx/1';run_id=$RunId;template=[IO.Path]::GetFileName($TemplatePath);parts=@($parts.ToArray());images=@($map.ToArray())}
}
