$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
# Run publication fixtures in a child scope, before other mock services.
& (Join-Path $PSScriptRoot 'Test-CuttingPublications.ps1')
. (Join-Path $root 'Modules\Gamme-Export.ps1')
. (Join-Path $root 'Modules\Spreadsheet-Export.ps1')
. (Join-Path $root 'Modules\Workshop-Documentation.ps1')
function Write-Log {param($Message,$Level) Write-Host $Message}
function Assert-Workshop {param([bool]$Condition,[string]$Message) if(-not $Condition){throw $Message};Write-Host ('PASS '+$Message)}
$temp=Join-Path ([IO.Path]::GetTempPath()) ('tsm-doc-test-'+[guid]::NewGuid().ToString('N'))
try{
    [void][IO.Directory]::CreateDirectory((Join-Path $temp 'previews'))
    $fake=[pscustomobject]@{ExporterCount=3}
    $fake | Add-Member ScriptMethod GetExporterFileType {param($i,$n,$e) $n.Value='Exporter '+$i;$e.Value=[string[]]@(if($i -lt 2){'*.stl'}else{'.step'})}
    $fake | Add-Member ScriptMethod IsExporterValid {param($i) return ($i -ne 0)}
    Assert-Workshop ((Get-TsmWorkshopExporter $fake @('step')).Index -eq 2) 'STEP discovery by extension'
    Assert-Workshop ($null -eq (Get-TsmWorkshopExporter $fake @('obj'))) 'unsupported exporter returns null'
    $oldDocs=$script:Documents
    try{
        $script:Documents=[pscustomobject]@{}
        $script:Documents | Add-Member ScriptMethod GetPdmObject {param($d) [pscustomobject]@{Id=$d.Pdm;IsEmpty=$false}}
        $a=[pscustomobject]@{Id=1;Pdm='P100';IsEmpty=$false};$b=[pscustomobject]@{Id=2;Pdm='P100';IsEmpty=$false}
        Assert-Workshop ((Get-TsmWorkshopDocumentKey $a) -eq (Get-TsmWorkshopDocumentKey $b)) 'stable PDM identity across document handles'
    }finally{$script:Documents=$oldDocs}
    Assert-Workshop ((Get-TsmWorkshopCuttingRole 'CuttingShape_1') -eq 'cutting_shape') 'native cutting solid role'
    Assert-Workshop ((Get-TsmWorkshopCuttingRole 'CRS') -eq 'cutting_profile') 'native cutting revolution role'
    Assert-Workshop ((Get-TsmWorkshopCuttingRole 'CARS') -eq 'collision_profile') 'collision profile is not cutting geometry'
    Assert-Workshop ((Get-TsmWorkshopCuttingRole 'Cutter_1') -eq 'cutter_parameters') 'cutter parameters do not identify a solid'
    $fakeTransform=[pscustomobject]@{R00=0;R01=1;R02=0;R10=-1;R11=0;R12=0;R20=0;R21=0;R22=1;Tx=0.1;Ty=-0.2;Tz=0.3;Px=0;Py=0;Pz=0;Si=1}
    $matrix=Convert-TsmWorkshopTransform $fakeTransform
    Assert-Workshop ($matrix.Count -eq 16 -and $matrix[3] -eq 100 -and $matrix[7] -eq -200 -and $matrix[11] -eq 300) 'native metres to row-major millimetres'
    $fakeFrame=[pscustomobject]@{Origin=[pscustomobject]@{X=.29;Y=0;Z=.90665};XDirection=[pscustomobject]@{X=1;Y=0;Z=0};YDirection=[pscustomobject]@{X=0;Y=1;Z=0};ZDirection=[pscustomobject]@{X=0;Y=0;Z=1}}
    $fm=Convert-TsmWorkshopFrame $fakeFrame
    Assert-Workshop ($fm.Count -eq 16 -and [math]::Abs($fm[3]-290) -lt 1e-8 -and [math]::Abs($fm[11]-906.65) -lt 1e-8) 'frame origin converted to mm; basis preserved'
    $fakeTransform.Si=2
    Assert-Workshop ($null -eq (Convert-TsmWorkshopTransform $fakeTransform)) 'non-rigid transform not exported as mounting evidence'
    Add-Type -AssemblyName System.Drawing
    $png=Join-Path $temp 'previews/environment-001.png'
    $bitmap=New-Object Drawing.Bitmap(32,32)
    try{$bitmap.SetPixel(0,0,[Drawing.Color]::Blue);$bitmap.Save($png,[Drawing.Imaging.ImageFormat]::Png)}finally{$bitmap.Dispose()}
    # Native exporter availability and Windows document export remain live checks.
    $oldDocs=$script:Documents;$oldApp=$script:Application
    try{
        [void][IO.Directory]::CreateDirectory((Join-Path $temp 'geometry'))
        $script:Application=$fake;$script:Documents=[pscustomobject]@{}
        $script:Documents | Add-Member ScriptMethod Exists {param($d) return $true}
        $script:Documents | Add-Member ScriptMethod CanExport {param($i,$d) return ($i -eq 2)}
        $script:Documents | Add-Member ScriptMethod Export {param($i,$d,$path) if($i -ne 2 -or $path -notmatch '\.step$'){throw 'Only STEP allowed'};[IO.File]::WriteAllText($path,"ISO-10303-21;`nEND-ISO-10303-21;")}
        $step=Get-TsmWorkshopExporter $fake @('step');$budget=@{Used=0L;Max=1000000;Busy=$false}
        $asset=New-TsmWorkshopAsset -Id 'step-only' -Group Machine -Label 'Fixture' -Scope 'Test' -Document ([pscustomobject]@{IsEmpty=$false;Id='D1'}) -Step $step -Root $temp -Budget $budget
        Assert-Workshop ($asset.step -eq 'geometry/step-only.step' -and $asset.step_data -and (Test-Path (Join-Path $temp $asset.step))) 'native STEP file exported and embedded'
        Assert-Workshop (@(Get-ChildItem (Join-Path $temp 'geometry') -File | Where-Object Extension -in @('.glb','.stl')).Count -eq 0) 'no GLB or STL geometry files'
        $script:Documents | Add-Member ScriptMethod CanExport {param($i,$d) return $false} -Force
        $asset=New-TsmWorkshopAsset -Id 'step-denied' -Group Machine -Label 'Fixture' -Scope 'Test' -Document ([pscustomobject]@{IsEmpty=$false;Id='D1'}) -Step $step -Root $temp -Budget $budget
        Assert-Workshop (-not $asset.step -and $asset.detail -match 'does not support') 'STEP rejection visible; no geometry substitution'
    }finally{$script:Documents=$oldDocs;$script:Application=$oldApp}

    $tools=@([pscustomobject]@{CamPdmId='CAM1';ElementKey='E1';ToolNumber='1';PdmId='P1';PdmName='Tool1'},[pscustomobject]@{CamPdmId='CAM1';ElementKey='E2';ToolNumber='1';PdmId='P1';PdmName='Tool1'})
    $map=@{'0'='tool-001';'1'='tool-002'}
    $op=[pscustomobject]@{CamPdmId='CAM1';ToolElementKey='E2';ToolNumber='1';ToolPdmId='P1'}
    Assert-Workshop ((Get-TsmWorkshopOperationAsset $op $tools $map) -eq 'tool-002') 'distinct double tools linked by native element'
    $op.ToolElementKey='';Assert-Workshop ((Get-TsmWorkshopOperationAsset $op $tools $map) -eq '') 'ambiguous operation link rejected'
    $payload=@{cam='test </script><script>window.injected=true</script>';entries=@();tools=@();operations=@()}
    New-TsmWorkshopHtml $payload $temp
    $html=[IO.File]::ReadAllText((Join-Path $temp 'Dossier.html'))
    Assert-Workshop ($html.Contains('\u003c') -and -not $html.Contains('</script><script>window.injected')) 'HTML data escaped'
    Assert-Workshop ($html.Contains('StepDocumentation.load') -and -not $html.Contains('NativeGlb.apply')) 'offline STEP-only loader embedded'
    Assert-Workshop ($html.Contains('root.WorkshopDraft=') -and -not $html.Contains('__TSM_DRAWING_EDITOR__')) 'portable drawing editor embedded in generated HTML'
    Assert-Workshop ($html.Contains('Fiches outils') -and $html.Contains("Gamme d'usinage") -and $html.Contains('function qmul')) 'professional report and trackball template present'
    Assert-Workshop ($html.Contains('function dimension(') -and $html.Contains('function rebuildScene(') -and $html.Contains('function downloadHtml(') -and $html.Contains('mini-3d')) 'interactive preparation and measurement template present'
    $rows=@([pscustomobject]@{Categorie='Environment';Document='Fixture';Portee='Source';Etat='Preview';Detail='';STEP='';Apercu='previews/environment-001.png';ImageOutil=''})
    $sheets=[ordered]@{'Apercus 3D'=[pscustomobject]@{Columns=@('Categorie','Document','Portee','Etat','Detail','STEP','Apercu','ImageOutil');Rows=$rows}}
    $xlsx=Join-Path $temp 'test.xlsx';[void](Export-TsmXlsx -Sheets $sheets -Path $xlsx -ImageRoot $temp)
    $zip=[IO.Compression.ZipFile]::OpenRead($xlsx)
    try{Assert-Workshop (@($zip.Entries | Where-Object FullName -like 'xl/media/*.png').Count -eq 1) 'geometry screenshot embedded in workbook';Assert-Workshop ($null -ne $zip.GetEntry('xl/drawings/drawing1.xml')) 'geometry image anchor exists'}finally{$zip.Dispose()}
    . (Join-Path $root 'Modules\Excel-Template-Export.ps1')
    $template=Join-Path $root 'Templates\TopSolid_Modele_Atelier_Pro_v5_3.xlsx'
    $testRun='0123456789abcdef0123456789abcdef'
    $source=[ordered]@{schema='tsm-workshop-excel/1';run_id=$testRun;cam='TEST';data=@{Project='TEST';Machines=@('M1');Parts=@('P1');Documents=@(@{Name='OP10'})};tools=@(@{WorkshopAsset='tool-001';T='1';Outil='Test';Type='Fraise';DiametreMm=10;Apercu=''});operations=@(@{WorkshopAsset='tool-001';OrdreExport=1;Operation='Test operation';T='1';ApercuOutil=''})}
    $pngData='data:image/png;base64,'+[Convert]::ToBase64String([IO.File]::ReadAllBytes($png))
    $pack=[ordered]@{schema='tsm-workshop-images/1';run_id=$testRun;images=@(@{asset='tool-001';png=$pngData});views=@(@{name='Montage';note='Test';png=$pngData})}
    $sourcePath=Join-Path $temp 'Workshop-excel-source.json';$imagesPath=Join-Path $temp 'Workshop-images.json'
    [IO.File]::WriteAllText($sourcePath,(ConvertTo-Json -InputObject $source -Depth 12));[IO.File]::WriteAllText($imagesPath,(ConvertTo-Json -InputObject $pack -Depth 12))
    $output=Join-Path $temp 'PreparedExcel'
    $templateHash=(Get-FileHash -LiteralPath $template).Hash
    $prepared=New-TsmWorkshopPreparedExcel -SourcePath $sourcePath -ImagesPath $imagesPath -TemplatePath $template -OutputRoot $output
    Assert-Workshop ((Test-Path -LiteralPath $prepared) -and (Test-Path -LiteralPath (Join-Path $output 'Montages/Montage-01.png'))) 'prepared Excel plus montage sidecar'
    $z=[IO.Compression.ZipFile]::OpenRead($prepared)
    try{Assert-Workshop (@($z.Entries | Where-Object FullName -like 'xl/media/*.png').Count -ge 1) 'prepared PNG embedded through existing template engine'}finally{$z.Dispose()}
    Assert-Workshop ((Get-FileHash -LiteralPath $template).Hash -eq $templateHash) 'source Excel template unchanged'
    $source.tools[0].Apercu='thumbs/tool-001.png'
    $source.operations[0].ApercuOutil='thumbs/tool-001.png'
    Assert-Workshop ((Get-TsmProperty $source.tools[0] 'WorkshopAsset') -eq 'tool-001') 'dictionary tool asset resolves'
    $directPath2=Join-Path $temp 'Direct-Images.xlsx'
    $direct=New-TsmWorkshopExcelBundle -TemplatePath $template -OutputPath $directPath2 -Data $source.data -ToolRows @($source.tools) -OperationRows @($source.operations) -ImageRoot $output -RunId $testRun
    Assert-Workshop ($direct.schema -eq 'tsm-workshop-xlsx/1' -and @($direct.images).Count -gt 0 -and @($direct.parts).Count -gt 0) 'direct HTML workbook and image mapping'
    Assert-Workshop (@($direct.images|Where-Object {$_.asset -ne 'tool-001'}).Count -eq 0) 'generated image mappings use exact asset IDs'
    Assert-Workshop ((Get-TsmWorkshopTemplatePath $null) -eq [IO.Path]::GetFullPath($template)) 'default Atelier Pro template when none selected'
    # A missing original preview must still reserve a mapped image slot for the browser.
    $missingRoot=Join-Path $temp 'MissingNativePreview'
    [void][IO.Directory]::CreateDirectory($missingRoot)
    $source.tools[0].Apercu=''
    $source.operations[0].ApercuOutil=''
    $missingBundle=New-TsmWorkshopExcelBundle -TemplatePath $template -OutputPath (Join-Path $missingRoot 'Source.xlsx') -Data $source.data -ToolRows @($source.tools) -OperationRows @($source.operations) -ImageRoot $missingRoot -RunId $testRun
    Assert-Workshop (@($missingBundle.images|Where-Object {$_.asset -eq 'tool-001'}).Count -gt 0) 'missing native preview still reserves exact tool image mapping'


    $pack.run_id='ffffffffffffffffffffffffffffffff';[IO.File]::WriteAllText($imagesPath,(ConvertTo-Json -InputObject $pack -Depth 12))
    $failed=$false;try{[void](New-TsmWorkshopPreparedExcel -SourcePath $sourcePath -ImagesPath $imagesPath -TemplatePath $template -OutputRoot (Join-Path $temp 'Mismatch'))}catch{$failed=$true}
    Assert-Workshop ($failed -and -not (Test-Path -LiteralPath (Join-Path $temp 'Mismatch'))) 'wrong dossier ID rejected before writing'
    Write-Host 'Workshop documentation offline Windows tests PASS.' -ForegroundColor Green
}finally{if(Test-Path -LiteralPath $temp){Remove-Item -LiteralPath $temp -Recurse -Force}}
