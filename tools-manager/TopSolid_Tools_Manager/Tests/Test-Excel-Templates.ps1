# Offline Windows PowerShell 5.1 smoke test; no TopSolid or Excel installation needed.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$archive=$null
$tmp=Join-Path ([IO.Path]::GetTempPath()) ('tsm-excel-recovery-'+[guid]::NewGuid().ToString('N'))
try {
    foreach ($relative in @('Modules\Spreadsheet-Export.ps1','Modules\Excel-Template-Export.ps1','Modules\Template-Picker.ps1')) {
        $path=Join-Path $root $relative
        $tokens=$null;$errors=$null
        [void][System.Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
        if ($errors.Count) { throw "$relative has $($errors.Count) parse errors: $($errors[0].Message)" }
        . $path
    }
    $templates=Join-Path $root 'Templates'
    $choices=@(Get-TsmExcelTemplateChoices $templates)
    $inventory=@(Get-TsmExcelWorkbookInventory $templates)
    if ($inventory.Count -ne 7) { throw 'Every real xlsx file must appear in the dropdown inventory' }
    if (@($inventory | Where-Object { -not $_.Compatible }).Count -ne 1) { throw 'Reference-only spreadsheet should be visible but marked unsupported' }
    if (@($choices | Where-Object { $_.Name -like '*Atelier*Clair*' }).Count -ne 1) { throw 'Atelier Clair v3 missing in dropdown' }
    if (@($choices | Where-Object { $_.Name -like '*Atelier*Essentiel*v4*' }).Count -ne 1) { throw 'Atelier Essentiel v4 missing in dropdown' }
    if (@($choices | Where-Object { $_.Name -like '*Atelier*Pro*v5 1*' }).Count -ne 1) { throw 'Atelier Pro v5.1 missing in dropdown' }
    if (@($choices | Where-Object { $_.Name -like '*Atelier*Pro*v5 2*' }).Count -ne 1) { throw 'Atelier Pro v5.2 missing in dropdown' }
    if (@($choices | Where-Object { $_.Name -like '*Atelier*Pro*v5 3*' }).Count -ne 1) { throw 'Atelier Pro v5.3 missing in dropdown' }
    if (@($choices | Where-Object { $_.Name -like '*Outils*Detail*' }).Count -ne 1) { throw 'Detailed v2 template missing in dropdown' }
    if (@($choices | Where-Object { $_.Name -match 'v9.18.1' }).Count) { throw 'Reference-only workbook incorrectly included in dropdown' }
    $ordered=@(
        [pscustomobject]@{T='T10';Outil='MILL_TEN'},
        [pscustomobject]@{T='T2';Outil='DRILL_TWO'}
    ) | Sort-Object @{Expression={Get-TsmNumericToolSortKey $_.T}}
    if ($ordered[0].T -ne 'T2') { throw 'Numeric tool ordering failed' }
    $mill=[pscustomobject]@{Type='Fraise 2 tailles';DiametreMm=12;DiametreSource='PDM';LongueurCoupeMm=24;Dents=4;QueueMm=12}
    if((Get-TsmWorkshopGeometry $mill) -notmatch 'Ø : 12 mm'){throw 'Milling diameter missing from workshop geometry'}
    $millWithCorner=[pscustomobject]@{Type='Fraise torique';DiametreMm=12;RayonBec=0.8}
    if((Get-TsmWorkshopGeometry $millWithCorner) -notmatch 'Ø : 12 mm'){throw 'A milling corner radius must not misclassify a cutter as turning'}
    # Synthetic CAM stream reproduces TopSolid's native component-scoped
    # flattened properties. Intentionally has a top-level assembly pseudo-ref.
    $camFixture=@'
Nom = Assembly T1
NuméroPièceFabricantOutil = R0.8 + TR
SortieQueueOutil = 35,003mm
$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.ComponentToolBody.InvalidDocument = Faux
Nom = BODY25
Référence fabricant = BODY-REF-25
Fabricant = MAKER-B
$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.ComponentInsert1.InvalidDocument = Faux
Nom = INSERT R0.8
Référence fabricant = ISO-INSERT-120608
Fabricant = MAKER-I
Code = ISO-INSERT-120608
$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.ComponentToolHolder.InvalidDocument = Faux
Nom = HOLDER
Référence fabricant = 4
Fabricant = INDEX
'@
    $parts=@(Get-TsmCamToolComponents $camFixture)
    if($parts.Count -ne 3){throw 'CAM component scoped parser should return exact three components'}
    $insert=@($parts | Where-Object Role -eq 'Insert')[0]
    $body=@($parts | Where-Object Role -eq 'Body')[0]
    if($insert.Manufacturer -ne 'MAKER-I' -or $insert.ManufacturerPartNumber -ne 'ISO-INSERT-120608') {throw 'Insert supplier is lost or mixed'}
    if($body.Manufacturer -ne 'MAKER-B' -or $body.ManufacturerPartNumber -ne 'BODY-REF-25'){throw 'Body supplier is lost or mixed'}
    $componentText=Get-TsmCamToolComponentText $camFixture
    $toolWithParts=[pscustomobject]@{CamParameterText=$camFixture;ComponentToolText=$componentText;PdmFunctionText='';PdmParameterText=''}
    $turnFromParts=Get-TsmTurningValues $toolWithParts @()
    if($turnFromParts.Plaquette -ne 'ISO-INSERT-120608' -or $turnFromParts.PorteOutil -ne 'BODY25') {throw 'CAM source assembly parts are not used for turning'}
    $holderOnly=[pscustomobject]@{CamParameterText=(($camFixture -split '\r?\n' | Where-Object {$_ -ne 'Nom = BODY25'}) -join "`n");ComponentToolText='';PdmFunctionText='';PdmParameterText=''}
    if((Get-TsmTurningValues $holderOnly @()).PorteOutil -ne 'HOLDER'){throw 'Machine-side holder must be the fallback when the body has no name'}
    if($turnFromParts.Sortie -notmatch '35,003') {throw 'CAM measured tool projection missing'}
    $turnRow=[pscustomobject]@{Type='Tournage extérieur';RayonBec='0,8 mm';Orientation='N';Sortie=$turnFromParts.Sortie;Plaquette=$turnFromParts.Plaquette;PorteOutil=$turnFromParts.PorteOutil;TexteComposants=$componentText;ReferenceFabricant='R0.8 + TR'}
    if((Get-TsmWorkshopGeometry $turnRow) -notmatch 'R bec : 0,8 mm' -or (Get-TsmWorkshopGeometry $turnRow) -notmatch 'Sortie : 35,003 mm'){throw 'Verified turning geometry is absent in workshop'}
    if((Get-TsmWorkshopAssembly $turnRow) -notmatch 'Corps : BODY25'){throw 'Tool body must not be labeled as machine turret'}
    if((Get-TsmWorkshopAssembly $turnRow) -notmatch 'Support : HOLDER'){throw 'Separate physical holder source missing'}
    if((Get-TsmWorkshopAssembly $turnRow) -match 'Plaquette : ISO-INSERT-120608'){throw 'Insert repeated in mounting column although verified part reference is in supplier column'}
    $withoutSupplier=[pscustomobject]@{Plaquette='GENERIC INSERT';PorteOutil='BODY';TexteComposants=''}
    if((Get-TsmWorkshopAssembly $withoutSupplier) -notmatch 'Plaquette : GENERIC INSERT'){throw 'Insert name must remain visible without a supplier reference'}
    $manufacturerOnly=[pscustomobject]@{Plaquette='GENERIC INSERT';PorteOutil='BODY';TexteComposants="COMPONENT: GENERIC INSERT`nCOMPONENT ROLE: Insert`nCOMPONENT MANUFACTURER: MAKER"}
    if((Get-TsmWorkshopAssembly $manufacturerOnly) -notmatch 'Plaquette : GENERIC INSERT'){throw 'Insert name must remain if only the manufacturer (without PN) is known'}
    $references=Get-TsmWorkshopReference $turnRow
    if($references -notmatch 'Plaquette : MAKER-I / ISO-INSERT-120608' -or $references -notmatch 'Corps : MAKER-B / BODY-REF-25'){throw 'Component references not correctly separated'}
    if($references -match 'R0.8 \+ TR'){throw 'Top-level assembly pseudo-ref must not replace component vendor refs'}
    if($references -notmatch 'INDEX / réf. brute 4'){throw 'Ambiguous numeric holder reference must be marked for verification'}
    $map=Get-TsmToolTemplateMap $turnRow
    if($map['tool.workshop_reference'] -notmatch 'MAKER-I / ISO-INSERT-120608' -or $map['tool.workshop_geometry'] -notmatch 'Sortie : 35,003 mm'){throw 'Report mapping must retain component evidence'}
    $nativeDiameter=Get-TsmNativeCamMachiningDiameterMm "DiamètreUsinage = 3,2mm`r`nDiamètreBasOutil = 1,85mm`r`nDiamètreQueueOutil = 10mm"
    if($nativeDiameter -ne 3.2){throw 'Native machining diameter incorrect'}
    if($null -ne (Get-TsmNativeCamMachiningDiameterMm 'DiamètreQueueOutil = 10mm')){throw 'Shank diameter must not be used'}
    $dimMill=[pscustomobject]@{TypeOutil='Fraise double chanfrein';DiametreMm=3.7;DiametreCorrection='1,85 mm'}
    $dimTurn=[pscustomobject]@{TypeOutil='Tournage intérieur';RayonBec='0,2 mm';RayonCorrection='0,3 mm'}
    if((Get-TsmWorkshopOperationDimension $dimMill) -ne 3.7 -or (Get-TsmWorkshopOperationDimension $dimMill -Correction) -ne 1.85){throw 'Milling geometry and correction must stay distinct'}
    if((Get-TsmWorkshopOperationDimension $dimTurn) -ne 'R0,2' -or (Get-TsmWorkshopOperationDimension $dimTurn -Correction) -ne 'R0,3'){throw 'Turning geometry and correction must stay distinct'}
    if((Get-TsmWorkshopOperationDimension $dimMill) -isnot [double]){throw 'Diameter must be a numeric Excel value'}
    $threadMill=[pscustomobject]@{Type='Fraise à fileter intérieure';TypeOutil='Fraise à fileter intérieure';DiametreMm=3.2;DiametreCorrection='=3,2mm'}
    if((Get-TsmWorkshopGeometry $threadMill) -notmatch 'Ø : 3,2 mm' -or (Get-TsmWorkshopOperationDimension $threadMill -Correction) -ne 3.2){throw 'Thread mill must use diameter, not turning radius'}
    if((Get-TsmNativeCamNoseRadiusMm 'RayonCoin = ,8mm') -ne 0.8){throw 'Native radius fallback incorrect'}
    if($null -ne (Get-TsmNativeCamNoseRadiusMm "RayonCoin = ,8mm`nRayonCoin = ,4mm")){throw 'Ambiguous nose radius must remain unknown'}
    $opMill=[pscustomobject]@{Type='Fraise 2 tailles';DiametreMm=10;DiametreSource='CAM lie'}
    if((Get-TsmWorkshopGeometry $opMill) -notmatch 'Ø CAM : 10 mm'){throw 'Linked CAM diameter must be clearly labeled'}
    $sameCamOp=[pscustomobject]@{CamPdmId='cam1';ToolElementKey='1001';ToolNumber=1;ToolPdmId='pdm1'}
    $turningTool=[pscustomobject]@{CamPdmId='cam1';ElementKey='1001';ToolNumber=1;PdmId='pdm1';ToolType='Tournage extérieur'}
    $otherNativeOp=[pscustomobject]@{CamPdmId='cam1';ToolElementKey='1002';ToolNumber=1;ToolPdmId='pdm1'}
    $foreignCamOp=[pscustomobject]@{CamPdmId='cam2';ToolElementKey='1001';ToolNumber=1;ToolPdmId='pdm1'}
    if((Get-TsmVerifiedOperationNoseRadius $sameCamOp $turningTool '0,8 mm') -ne '0,8 mm'){throw 'Verified turning nose radius must be exported'}
    if(Get-TsmVerifiedOperationNoseRadius $otherNativeOp $turningTool '0,8 mm'){throw 'Different native T1 tool instance must not receive radius'}
    if(Get-TsmVerifiedOperationNoseRadius $foreignCamOp $turningTool '0,8 mm'){throw 'Radius must not cross CAM documents'}
    if(Get-TsmVerifiedOperationNoseRadius $sameCamOp ([pscustomobject]@{CamPdmId='cam1';ElementKey='';ToolNumber=1;PdmId='pdm1';ToolType='Tournage extérieur'}) '0,8 mm'){throw 'Missing native tool key must not fall back to shared T1/PDM'}
    if(Get-TsmVerifiedOperationNoseRadius $sameCamOp ([pscustomobject]@{CamPdmId='cam1';ElementKey='1001';ToolNumber=1;PdmId='pdm1';ToolType='Fraise torique'}) '0,8 mm'){throw 'Milling corner radius is not a turning nose radius'}
    if(Get-TsmVerifiedOperationNoseRadius $sameCamOp $turningTool '0,8'){throw 'Do not assume units of a radius'}
    $turn=[pscustomobject]@{Type='Tournage extérieur';RayonBec='0,8';Orientation='N'}
    if((Get-TsmWorkshopGeometry $turn) -notmatch 'R bec : 0,8 mm'){throw 'Turning nose radius missing'}
    if((Get-TsmVerifiedOperationDiameterMm -LinkedOperations @([pscustomobject]@{ToolDiameter=12},[pscustomobject]@{ToolDiameter=12.0001})) -ne 12){throw 'Consistent linked CAM diameter not resolved'}
    if($null -ne (Get-TsmVerifiedOperationDiameterMm -LinkedOperations @([pscustomobject]@{ToolDiameter=12},[pscustomobject]@{ToolDiameter=15}))){throw 'Conflicting CAM diameters must not be guessed'}
    $nativeTool=[pscustomobject]@{ElementKey='cam-tool-1';CamPdmId='cam-a';PdmId='pdm-1';ToolNumber=3}
    if(-not (Test-TsmStrongCamToolLink ([pscustomobject]@{ToolElementKey='cam-tool-1';CamPdmId='cam-a'}) $nativeTool)){throw 'Strong CAM link rejected'}
    if(Test-TsmStrongCamToolLink ([pscustomobject]@{ToolElementKey='cam-tool-2';CamPdmId='cam-a';ToolNumber=3}) $nativeTool){throw 'Same T with wrong tool key must be rejected'}
    if(Test-TsmStrongCamToolLink ([pscustomobject]@{ToolNumber=3;CamPdmId='cam-a'}) $nativeTool){throw 'T-only fallback must not supply tool diameter'}

    [void](New-Item -ItemType Directory -Path (Join-Path $tmp 'thumbs') -Force)
    $png=[Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/hAAAAABJRU5ErkJggg==')
    [IO.File]::WriteAllBytes((Join-Path $tmp 'thumbs\tool-001.png'),$png)
    [IO.File]::WriteAllBytes((Join-Path $tmp 'thumbs\tool-002.png'),$png)
    $toolRows=@(
        [pscustomobject]@{T=2;Outil='DRILL_TWO';OutilMonte='Asm2';Apercu='thumbs/tool-002.png';NombreOperations=1;Fabricant='TEST';DiametreMm=8;Role='Drill';LongueurCoupeMm=25},
        [pscustomobject]@{T=10;Outil='MILL_TEN';OutilMonte='Asm10';Apercu='thumbs/tool-001.png';NombreOperations=1;Fabricant='TEST';DiametreMm=12;Role='Mill';LongueurCoupeMm=30}
    )
    $opRows=@(
        [pscustomobject]@{OrdreExport=1;Operation='FIRST_OPERATION';Description='FIRST_OPERATION';Programme='OP10';Phase='OP10';WCS='G54';T=10;Outil='MILL_TEN';ApercuOutil='thumbs/tool-001.png';LiaisonOutil='PDM confirme';TypeOutil='Tournage extérieur';RayonBec='0,8 mm';RayonCorrection='0,8 mm';RPM=2400;VcMMin=130;VfMmMin=700;FMmRev=0.29;FzMm=0.0725;SensUsinage='Avalant';MethodeCompensation='Corrigé';DiametreCorrection='=20,05mm';CodeCompensation='True'},
        [pscustomobject]@{OrdreExport=2;Operation='SECOND_OPERATION';Description='SECOND_OPERATION';Programme='OP20';Phase='OP20';WCS='G55';T=2;Outil='DRILL_TWO';ApercuOutil='thumbs/tool-002.png';LiaisonOutil='PDM confirme';TypeOutil='Foret hélicoïdal';DiametreMm=8;DiametreCorrection='8 mm';RPM=1800;VcMMin=110;VfMmMin=400;FMmRev=0.2}
    )
    $data=[pscustomobject]@{Project='TEST_PROJECT';Machines=@('DMU');Parts=@('TEST_PART');Documents=@([pscustomobject]@{Name='CAM_TEST'})}
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    foreach ($choice in $choices) {
        $before=(Get-FileHash -LiteralPath $choice.Path -Algorithm SHA256).Hash
        $target=Join-Path $tmp ([IO.Path]::GetFileName($choice.Path))
        [void](Export-TsmExcelTemplate -TemplatePath $choice.Path -OutputPath $target -Data $data -ToolRows $toolRows -OperationRows $opRows -ImageRoot $tmp)
        $after=(Get-FileHash -LiteralPath $choice.Path -Algorithm SHA256).Hash
        if ($before -ne $after) { throw 'Source template was modified' }
        if (-not (Test-Path -LiteralPath $target)) { throw 'Output report was not created' }
        $archive=[IO.Compression.ZipFile]::OpenRead($target)
        try {
            $content=''
            $drawingCount=0
            foreach ($entry in $archive.Entries) {
                if ($entry.FullName -match '^xl/worksheets/sheet[0-9]+\.xml$') {
                    $reader=[IO.StreamReader]::new($entry.Open())
                    try { $content += $reader.ReadToEnd() } finally { $reader.Dispose() }
                }
                if ($entry.FullName -match '^xl/drawings/.+\.xml$') { $drawingCount++ }
            }
            if ($content -notmatch 'DRILL_TWO' -or $content -notmatch 'MILL_TEN') { throw 'Tool placeholders were not populated' }
            if ($content -notmatch 'FIRST_OPERATION' -or $content -notmatch 'SECOND_OPERATION') { throw 'Operation placeholders were not populated' }
            if ($choice.Name -match 'Atelier Pro v5 3') {
                if ($content -notmatch 'Ø / R' -or $content -notmatch '>R0,8<' -or $content -match '>R0,8 mm<') { throw 'Atelier Pro v5.3 must display native turning nose radius per operation' }
            }
            if ($choice.Name -match 'Atelier Pro') {
                if ($content -notmatch 'Ø : 8 mm' -or $content -notmatch 'Ø : 12 mm') { throw 'Atelier Pro must display milling cutter diameters' }
                if ($content -match 'tool\.workshop_geometry|operation\.workshop_name') { throw 'Workshop placeholders were not resolved' }
            }
            if ($choice.Name -match 'Essentiel') {
                if ($content -notmatch 'Corrigé' -or $content -notmatch 'Avalant' -or $content -notmatch '20,05mm') { throw 'CAM technology placeholders were not populated' }
            }
            if ($drawingCount -eq 0) { throw 'Expected image drawing was not generated' }
        } finally { $archive.Dispose();$archive=$null }
        Write-Host ('PASS: '+$choice.Name+' (valid ZIP, tool and operation values, image, original untouched)') -ForegroundColor Green
    }
    Write-Host 'PASS: Offline Excel template checks completed.' -ForegroundColor Green
    exit 0
} catch {
    Write-Host ('FAIL: '+$_.Exception.ToString()) -ForegroundColor Red
    exit 1
} finally {
    if ($null -ne $archive) { $archive.Dispose() }
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
