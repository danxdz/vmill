# Restore Excel for an existing native dossier without connecting to TopSolid.
param([string]$DossierFolder,[string]$TemplatePath)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Modules\Spreadsheet-Export.ps1')
. (Join-Path $PSScriptRoot 'Modules\Excel-Template-Export.ps1')
. (Join-Path $PSScriptRoot 'Modules\Workshop-Documentation.ps1')
if(-not $DossierFolder){
    Add-Type -AssemblyName System.Windows.Forms
    $dialog=New-Object Windows.Forms.FolderBrowserDialog
    $dialog.Description='Select the extracted native dossier folder (Workshop-excel-source.json)'
    try{if($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK){exit 0};$DossierFolder=$dialog.SelectedPath}finally{$dialog.Dispose()}
}
$root=[IO.Path]::GetFullPath($DossierFolder)
$sourcePath=Join-Path $root 'Workshop-excel-source.json';$htmlPath=Join-Path $root 'Dossier.html'
if(-not (Test-Path -LiteralPath $sourcePath -PathType Leaf) -or -not (Test-Path -LiteralPath $htmlPath -PathType Leaf)){throw 'Select the original native dossier folder, not the ZIP or a portable VMILL export.'}
if((Get-Item -LiteralPath $sourcePath).Length -gt 30MB -or (Get-Item -LiteralPath $htmlPath).Length -gt 200MB){throw 'Dossier exceeds restore limits.'}
$source=Get-Content -LiteralPath $sourcePath -Raw -Encoding UTF8 | ConvertFrom-Json
$raw=[IO.File]::ReadAllText($htmlPath)
$match=[regex]::Match($raw,'(?s)<script type="application/json" id="dossier-data">(.*?)</script>')
if(-not $match.Success){throw 'Dossier payload not found.'}
$payload=$match.Groups[1].Value | ConvertFrom-Json
if($source.schema -ne 'tsm-workshop-excel/1' -or $source.run_id -cne $payload.run_id){throw 'Source and dossier IDs do not match.'}
if($payload.geometry_pipeline -ne 'step_only'){throw 'Legacy dossier: re-export STEP before restoring documentation.'}
if(-not $TemplatePath){$TemplatePath=Get-TsmWorkshopTemplatePath $null}
$stamp=(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8)
$name='Gamme-Atelier-'+$stamp+'.xlsx';$target=Join-Path $root $name
$bundle=New-TsmWorkshopExcelBundle -TemplatePath $TemplatePath -OutputPath $target -Data $source.data -ToolRows @($source.tools) -OperationRows @($source.operations) -ImageRoot $root -RunId $source.run_id
$payload | Add-Member NoteProperty excel_bundle $bundle -Force
# Embedded workbook is self-contained; no stale initial-workbook link.
$payload | Add-Member NoteProperty custom_excel '' -Force
$payload | Add-Member NoteProperty has_excel $false -Force
$template=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Documentation\Dossier.template.html'))
$template=$template.Replace('__TSM_MOUNT_ENGINE__',[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Documentation\MountingEngine.js')))
$template=$template.Replace('__TSM_CUTTING_ROLES__',[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Documentation\CuttingRoles.js')))
$renderAssets=@(@('pv-three-b64','three.module.min.js'),@('pv-room-b64','RoomEnvironment.js'),@('pv-occ-b64','occt-import-js.js'),@('pv-wasm-b64','occt-import-js.wasm'))
$tags=foreach($pair in $renderAssets){'<script type="application/octet-stream" id="'+$pair[0]+'">'+[Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path (Join-Path $PSScriptRoot 'Documentation\RenderVendor') $pair[1])))+'</script>'}
$template=$template.Replace('__TSM_RENDER_ASSETS__',($tags -join "`n"))
$json=(ConvertTo-Json -InputObject $payload -Depth 30 -Compress).Replace('<','\u003c').Replace('>','\u003e').Replace('&','\u0026')
$out=Join-Path $root ('Dossier-Excel-'+$stamp+'.html')
[IO.File]::WriteAllText($out,$template.Replace('__TSM_DOSSIER_DATA__',$json),(New-Object Text.UTF8Encoding($false)))
Write-Host ('Workbook: '+$target)
Write-Host ('Updated dossier: '+$out)
Start-Process -FilePath $out
