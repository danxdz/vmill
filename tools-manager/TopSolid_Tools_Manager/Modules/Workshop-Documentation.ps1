# Additive workshop documentation. All Automation calls use the existing Tools Manager STA.
# Only export selected source documents; no edits, tool transfer, motion, postprocessing or PDM saves.
$script:TsmWorkshopDocumentationRoot = Join-Path $PSScriptRoot '..\Documentation'
. (Join-Path $PSScriptRoot 'Workshop-Mounting.ps1')
. (Join-Path $PSScriptRoot 'Workshop-StepCache.ps1')
. (Join-Path $PSScriptRoot 'VMill-Machine.ps1')
. (Join-Path $PSScriptRoot 'Workshop-Setup.ps1')
. (Join-Path $PSScriptRoot 'Operation-DrivenPoints.ps1')
. (Join-Path $PSScriptRoot 'Operation-PointGeometry.ps1')
. (Join-Path $PSScriptRoot 'Workshop-Stickout.ps1')
. (Join-Path $PSScriptRoot 'Workshop-ResultStock.ps1')
. (Join-Path $PSScriptRoot 'Workshop-FinishedPart.ps1')
. (Join-Path $PSScriptRoot 'Workshop-CamStickout.ps1')
. (Join-Path $PSScriptRoot 'Workshop-SetupAssemblies.ps1')
. (Join-Path $PSScriptRoot 'Workshop-Cutting.ps1')
. (Join-Path $PSScriptRoot 'Workshop-ExcelBridge.ps1')
function ConvertTo-TsmWorkshopNumberOrNull {
    param($Value)
    if($null -eq $Value -or $Value -is [System.Management.Automation.PSCustomObject] -or $Value -is [System.Collections.IDictionary]){return $null}
    $number=0.0
    if([double]::TryParse(([string]$Value).Replace(',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number) -and -not [double]::IsNaN($number) -and -not [double]::IsInfinity($number)){return $number}
    return $null
}
function Get-TsmWorkshopExporter {
    param($Application,[string[]]$Extensions)
    for($i=0;$i -lt $Application.ExporterCount;$i++){
        [string]$name=''; [string[]]$ext=@()
        try{
            [void]$Application.GetExporterFileType($i,[ref]$name,[ref]$ext)
            if(-not $Application.IsExporterValid($i)){continue}
            foreach($e in $ext){
                $normalized=([string]$e).Trim().TrimStart([char[]]'*.').ToLowerInvariant()
                if($Extensions -contains $normalized){return [pscustomobject]@{Index=$i;Extension=$normalized;Name=$name}}
            }
        }catch{Write-Log ('Workshop exporter discovery: '+$_.Exception.Message) 'WARN'}
    }
    return $null
}
function Get-TsmWorkshopExporterInventory {
    param($Application)
    for($i=0;$i -lt $Application.ExporterCount;$i++){
        [string]$name='';[string[]]$ext=@();$valid=$null;$errorText=''
        try{[void]$Application.GetExporterFileType($i,[ref]$name,[ref]$ext);$valid=$Application.IsExporterValid($i)}catch{$errorText=$_.Exception.Message}
        [pscustomobject]@{index=$i;name=$name;extensions=@($ext);licensed=$valid;error=$errorText}
    }
}
# Document IDs and PDM IDs are different identity domains; compare them separately.
function Get-TsmWorkshopDocumentKey {
    param($Document)
    if($null -eq $Document -or $Document.IsEmpty){return ''}
    try{$p=$script:Documents.GetPdmObject($Document);if($p -and -not $p.IsEmpty -and $p.Id){return ('pdm:'+ [string]$p.Id)}}catch{}
    if($Document.Id){return ('doc:'+ [string]$Document.Id)}
    return ''
}
function Resolve-TsmWorkshopCamSource {
    param($DefaultDocument,[string]$PdmId,[array]$References)
    $sourceMatches=@($References|Where-Object {$_.pdm_id -ceq $PdmId}|Group-Object revision|ForEach-Object {$_.Group[0]})
    $doc=$DefaultDocument;$status='library_source_unverified'
    if($sourceMatches.Count -eq 1){$doc=$sourceMatches[0].document;$status='cam_reference_unique'}elseif($sourceMatches.Count -gt 1){$status='cam_reference_ambiguous'}
    return [pscustomobject]@{document=$doc;evidence=[ordered]@{status=$status;pdm_id=$PdmId;library_document_id=(Get-TsmWorkshopRevision $DefaultDocument);geometry_document_id=(Get-TsmWorkshopRevision $doc);cam_revisions=@($sourceMatches|ForEach-Object {$_.revision})}}
}
# Read-only appearance inventory. IDs are native; never map STEP faces by order.
function Get-TsmWorkshopAppearance {
    param($Document,[hashtable]$ReadBudget,[int]$Depth=0)
    $key=Get-TsmWorkshopRevision $Document
    # Cache only successful complete evidence, within this one export. Never
    # reuse a partial traversal or evidence from a previous CAM/export.
    if($key -and $null -ne $script:TsmExportAppearanceCache -and $script:TsmExportAppearanceCache.ContainsKey($key)){
        return $script:TsmExportAppearanceCache[$key]
    }
    $result=Get-TsmWorkshopAppearanceCore -Document $Document -ReadBudget $ReadBudget -Depth $Depth
    if($key -and $null -ne $script:TsmExportAppearanceCache -and $result.status -in @('read','components_read','no_direct_shapes') -and @($result.warnings).Count -eq 0){
        $script:TsmExportAppearanceCache[$key]=$result
    }
    return $result
}
function Get-TsmWorkshopAppearanceCore {
    param($Document,[hashtable]$ReadBudget,[int]$Depth=0)
    if(-not $ReadBudget){$ReadBudget=@{documents=0;faces=300;seen=@{}}}
    $result=[ordered]@{schema='tsm-native-appearance/1';status='unavailable';source_document_id=(Get-TsmWorkshopRevision $Document);shapes=@();components=@();warnings=@()}
    $revision=[string]$result.source_document_id
    if($Depth -gt 3 -or $ReadBudget.documents -ge 32 -or ($revision -and $ReadBudget.seen.ContainsKey($revision))){$result.status='partial';$result.warnings+=@('Appearance traversal depth/document/cycle limit');return [pscustomobject]$result}
    $ReadBudget.documents++;if($revision){$ReadBudget.seen[$revision]=$true}
    if($null -eq $script:Shapes -or $null -eq $script:Elements){return [pscustomobject]$result}
    try {
        $shapes=@($script:Shapes.GetShapes($Document));$result.status=if($shapes.Count){'read'}else{'no_direct_shapes'};$result.shape_count=$shapes.Count;$remaining=[int]$ReadBudget.faces
        foreach($shape in ($shapes | Select-Object -First 100)){
            $r=[ordered]@{native_key=(Get-TsmWorkshopNativeKey $shape);name='';color=$null;face_colors=@();face_count=0;faces_complete=$false}
            try{$r.name=[string]$script:Elements.GetName($shape)}catch{}
            try{$c=$script:Elements.GetColor($shape);if($null -ne $c -and -not $c.IsEmpty){$r.color=('#{0:X2}{1:X2}{2:X2}' -f [int]$c.R,[int]$c.G,[int]$c.B)}}catch{$result.warnings+=@('Element color: '+$_.Exception.Message)}
            try{$faces=@($script:Shapes.GetFaces($shape));$r.face_count=$faces.Count;$limit=[math]::Min($remaining,$faces.Count);foreach($face in ($faces | Select-Object -First $limit)){$c=$script:Shapes.GetFaceColor($face);if($null -ne $c -and -not $c.IsEmpty){$r.face_colors+=@([ordered]@{native_id=[string]$face;color=('#{0:X2}{1:X2}{2:X2}' -f [int]$c.R,[int]$c.G,[int]$c.B)})}};$r.faces_complete=$faces.Count -le $limit;$remaining-=$limit}catch{$result.warnings+=@('Face color: '+$_.Exception.Message)}
            $result.shapes+=@($r)
        }
        if($shapes.Count -gt 100 -or @($result.shapes|Where-Object {-not $_.faces_complete}).Count -gt 0){$result.status='partial'}
        $ReadBudget.faces=$remaining
        if($shapes.Count -eq 0 -and $null -ne $script:Assemblies -and $script:Assemblies.IsAssembly($Document)){
            foreach($occ in @($script:Assemblies.GetParts($Document))){
                if($ReadBudget.documents -ge 32){$result.status='partial';$result.warnings+=@('Appearance component document limit');break}
                try{$definition=$script:Assemblies.GetOccurrenceDefinition($occ);if($null -eq $definition -or $definition.IsEmpty){continue};$child=Get-TsmWorkshopAppearance -Document $definition -ReadBudget $ReadBudget -Depth ($Depth+1);$result.components+=@([ordered]@{occurrence_key=(Get-TsmWorkshopNativeKey $occ);source_document_id=(Get-TsmWorkshopRevision $definition);evidence=$child});if($child.status -eq 'partial'){$result.status='partial'}}catch{$result.status='partial';$result.warnings+=@('Component appearance: '+$_.Exception.Message)}
            }
            if($result.components.Count -and $result.status -ne 'partial'){$result.status='components_read'}
        }
    }catch{$result.warnings+=@($_.Exception.Message)}
    return [pscustomobject]$result
}
function New-TsmWorkshopAsset {
    param([string]$Id,[string]$Group,[string]$Label,[string]$Scope,$Document,$Step,[string]$Root,[hashtable]$Budget)
    $entry=[ordered]@{id=$Id;group=$Group;label=$Label;scope=$Scope;status='Unavailable';detail='';step='';step_data='';color_detail='';preview='';mesh=$null;fallback_png='';fallback_kind=''}
    $issues=New-Object 'System.Collections.Generic.List[string]'
    if($Budget.Busy){$issues.Add('STEP not attempted: previous active-command error.')}
    elseif(-not $Step){$issues.Add('No licensed STEP exporter found.')}
    else{
        $relative='geometry/'+$Id+'.'+$Step.Extension
        $path=Join-Path $Root $relative
        try{
            if($null -eq $Document -or $Document.IsEmpty -or -not $script:Documents.Exists($Document)){throw 'Source document unavailable.'}
            if(-not $script:Application.IsExporterValid($Step.Index) -or -not $script:Documents.CanExport($Step.Index,$Document)){throw 'Native STEP exporter does not support this document.'}
            if(Test-Path -LiteralPath $path){throw 'Refusing to overwrite geometry.'}
            # Native exporter defaults retained; actual STEP color schema verified by importer, not assumed.
            $cacheIdentity=Get-TsmStepCacheIdentity -Document $Document -Step $Step -Group $Group
            $cacheHit=Copy-TsmCachedStep -Identity $cacheIdentity -Destination $path
            if($cacheHit){
                $script:TsmExportStepCacheContext.Hits++
                if(Get-Command Set-UiBusyMessage -ErrorAction SilentlyContinue){Set-UiBusyMessage ('Reusing unchanged native STEP: '+$Id)}
            }else{
                if($script:TsmExportStepCacheContext){$script:TsmExportStepCacheContext.Misses++}
                if(Get-Command Set-UiBusyMessage -ErrorAction SilentlyContinue){Set-UiBusyMessage ('Exporting STEP: '+$Id)}
                [void]$script:Documents.Export($Step.Index,$Document,$path)
            }
            if(-not (Test-Path -LiteralPath $path -PathType Leaf)){throw 'No STEP file returned.'}
            $item=Get-Item -LiteralPath $path
            $sr=[IO.File]::OpenText($path);try{$header=$sr.ReadLine()}finally{$sr.Dispose()}
            if($header -notmatch 'ISO-10303-21'){throw 'STEP exchange header absent.'}
            if(-not $cacheHit -and $cacheIdentity){
                $afterIdentity=Get-TsmStepCacheIdentity -Document $Document -Step $Step -Group $Group
                if($afterIdentity -and $afterIdentity.key -ceq $cacheIdentity.key){Save-TsmCachedStep -Identity $cacheIdentity -Source $path}
            }
            $entry.step=$relative
            $entry.color_detail='Native STEP appearance; OCCT reads component/face colors. API appearance overrides not independently verified.'
            $encodedSize=4*[math]::Ceiling($item.Length/3.0)
            if($Budget.Used+$encodedSize -le $Budget.Max){
                $entry.step_data=[Convert]::ToBase64String([IO.File]::ReadAllBytes($path));$Budget.Used+=$entry.step_data.Length
                $entry.status='STEP exported; offline OCCT conversion on opening'
            }else{$entry.status='STEP exported; embedding limit reached';$issues.Add('STEP source retained on disk; use local import in Gamme Config.')}
        }catch{$issues.Add('STEP: '+$_.Exception.Message);if($_.Exception.ToString() -match '(?i)while a command is active'){$Budget.Busy=$true}}
    }
    if($entry.step -and -not $Budget.Busy){try{if(Get-Command Set-UiBusyMessage -ErrorAction SilentlyContinue){Set-UiBusyMessage ('Reading native colors: '+$Id)};$entry.native_appearance=Get-TsmWorkshopAppearance $Document}catch{$issues.Add('Appearance inventory: '+$_.Exception.Message)}}
    $entry.frames=@()
    if($entry.step -and -not $Budget.Busy){try{if(Get-Command Set-UiBusyMessage -ErrorAction SilentlyContinue){Set-UiBusyMessage ('Reading native frames: '+$Id)};$entry.frames=@(Get-TsmWorkshopDocumentFrames $Document)}catch{$issues.Add('Frame inventory: '+$_.Exception.Message)}}
    if($Group -eq 'Tools' -and $Document -and -not $Document.IsEmpty -and -not $Budget.Busy){try{if(Get-Command Set-UiBusyMessage -ErrorAction SilentlyContinue){Set-UiBusyMessage ('Reading native cutting geometry: '+$Id)};$entry.native_cutting=Get-TsmWorkshopCuttingEvidence $Document}catch{$issues.Add('Native cutting functions: '+$_.Exception.Message)}}
    $entry.detail=$issues -join ' | '
    return [pscustomobject]$entry
}
function New-TsmWorkshopHtml {
    param($Payload,[string]$Root)
    $template=[IO.File]::ReadAllText((Join-Path $script:TsmWorkshopDocumentationRoot 'Dossier.template.html'))
    $template=$template.Replace('__TSM_MOUNT_ENGINE__',[IO.File]::ReadAllText((Join-Path $script:TsmWorkshopDocumentationRoot 'MountingEngine.js')))
    $template=$template.Replace('__TSM_CUTTING_ROLES__',[IO.File]::ReadAllText((Join-Path $script:TsmWorkshopDocumentationRoot 'CuttingRoles.js')))
    $template=$template.Replace('__TSM_DRAWING_EDITOR__',[IO.File]::ReadAllText((Join-Path $script:TsmWorkshopDocumentationRoot 'DrawingEditor.js')))
    $Payload.geometry_pipeline='step_only'
    $json=ConvertTo-Json -InputObject $Payload -Depth 16 -Compress
    # Reuse CAD normals/topological edges by STEP content hash. Portable runtime;
    # no add-in, installation or native document changes. OCCT remains a fallback.
    $renderPython=Join-Path $script:TsmWorkshopDocumentationRoot '..\CadBackend\runtime\python.exe'
    if(Test-Path -LiteralPath $renderPython -PathType Leaf){
        # The bundled python.exe is denied writes in dossier folders and in LOCALAPPDATA on this PC
        # (WinError 5). Work files and the shared cache live in the app's own CadBackend\work, which it
        # can write; PowerShell creates the folders first. Native stderr must not throw under
        # ErrorActionPreference=Stop, which previously discarded a good render pack.
        $renderWork=[IO.Path]::GetFullPath((Join-Path $script:TsmWorkshopDocumentationRoot '..\CadBackend\work'))
        $renderCache=Join-Path $renderWork 'cad-render-cache'
        [void][IO.Directory]::CreateDirectory($renderCache)
        $renderInput=Join-Path $renderWork ('cad-render-'+[guid]::NewGuid().ToString('N')+'.json')
        $previousPreference=$ErrorActionPreference
        try{
            if(Get-Command Set-UiBusyMessage -ErrorAction SilentlyContinue){Set-UiBusyMessage 'Preparing CAD render meshes and edges'}
            [IO.File]::WriteAllText($renderInput,$json,(New-Object Text.UTF8Encoding($false)))
            $renderScript=Join-Path $script:TsmWorkshopDocumentationRoot '..\CadBackend\prepare_render_meshes.py'
            $ErrorActionPreference='Continue'
            $renderOutput=@(& $renderPython $renderScript $renderInput $renderCache 2>&1 | ForEach-Object {[string]$_})
            $renderExit=$LASTEXITCODE
            $ErrorActionPreference=$previousPreference
            $renderText=($renderOutput|Select-Object -Last 12) -join ' | '
            if($renderExit -eq 0){
                $json=[IO.File]::ReadAllText($renderInput)
                if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('CAD render: '+$renderText)}
            }else{
                if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('CAD render preparation failed (exit '+$renderExit+'): '+$renderText) 'WARN'}
                Write-Warning 'CAD render preparation failed; OCCT fallback retained.'
            }
        }catch{
            $ErrorActionPreference=$previousPreference
            if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('CAD rendering unavailable: '+$_.Exception.Message) 'WARN'}
            Write-Warning ('CAD rendering unavailable: '+$_.Exception.Message)
        }finally{$ErrorActionPreference=$previousPreference;if(Test-Path -LiteralPath $renderInput){Remove-Item -LiteralPath $renderInput -ErrorAction SilentlyContinue}}
    }
    # Optional pre-conversion: no runtime installation or network; HTML handles cache misses.
    $node=Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if($node){
        $cacheInput=Join-Path $Root 'step-cache-payload.tmp.json'
        try{
            [IO.File]::WriteAllText($cacheInput,$json,(New-Object Text.UTF8Encoding($false)))
            $converter=Join-Path $script:TsmWorkshopDocumentationRoot '..\Convert-Workshop-Cache.js'
            $cacheDir=Join-Path (Split-Path -Parent $Root) '.tsm-step-cache'
            & $node.Source $converter $cacheInput $cacheDir 2>&1 | Out-Null
            if($LASTEXITCODE -eq 0){
                $json=[IO.File]::ReadAllText($cacheInput)
                $cadPython=Join-Path $script:TsmWorkshopDocumentationRoot '..\CadBackend\runtime\python.exe'
                $appearanceScript=Join-Path $script:TsmWorkshopDocumentationRoot '..\CadBackend\step_appearance.py'
                # The bundled drawing worker must not enable an expensive extra
                # appearance pass during every native dossier export.
                $appearanceOptIn=Join-Path $script:TsmWorkshopDocumentationRoot '..\CadBackend\enable-export-appearance.flag'
                if((Test-Path -LiteralPath $cadPython -PathType Leaf) -and (Test-Path -LiteralPath $appearanceOptIn -PathType Leaf)){
                    try{& $cadPython $appearanceScript $cacheInput 2>&1 | Out-Null
                        if($LASTEXITCODE -eq 0){$json=[IO.File]::ReadAllText($cacheInput)}
                    }catch{Write-Warning ('XCAF appearance unavailable: '+$_.Exception.Message)}
                }
            }
        }catch{Write-Warning ('OCCT cache preparation deferred to browser: '+$_.Exception.Message)}finally{if(Test-Path -LiteralPath $cacheInput){Remove-Item -LiteralPath $cacheInput -ErrorAction SilentlyContinue}}
    }
    # Prevent any source name/comment from closing the inert JSON script tag.
    $json=$json.Replace('<','\u003c').Replace('>','\u003e').Replace('&','\u0026')
    if(([regex]::Matches($template,'__TSM_DOSSIER_DATA__')).Count -ne 1){throw 'Invalid dossier template.'}
    $configTemplate=[IO.File]::ReadAllText((Join-Path $script:TsmWorkshopDocumentationRoot 'Gamme-Config.template.html'))
    foreach($pair in @(@('__TSM_MOUNT_ENGINE__','MountingEngine.js'),@('__TSM_CUTTING_ROLES__','CuttingRoles.js'),@('__TSM_DRAWING_EDITOR__','DrawingEditor.js'))){$configTemplate=$configTemplate.Replace($pair[0],[IO.File]::ReadAllText((Join-Path $script:TsmWorkshopDocumentationRoot $pair[1])))}
    $renderAssets=@(
        @('pv-three-b64','three.module.min.js'),
        @('pv-room-b64','RoomEnvironment.js'),
        @('pv-occ-b64','occt-import-js.js'),
        @('pv-wasm-b64','occt-import-js.wasm')
    )
    $renderTags=foreach($pair in $renderAssets){
        $assetPath=Join-Path (Join-Path $script:TsmWorkshopDocumentationRoot 'RenderVendor') $pair[1]
        '<script type="application/octet-stream" id="'+$pair[0]+'">'+[Convert]::ToBase64String([IO.File]::ReadAllBytes($assetPath))+'</script>'
    }
    $configTemplate=$configTemplate.Replace('__TSM_RENDER_ASSETS__',($renderTags -join "`n"))
    $template=$template.Replace('__TSM_RENDER_ASSETS__',($renderTags -join "`n"))
    # Both entry points normally share one template: build the large page once and
    # copy the file instead of re-encoding the same embedded payload twice.
    $dossierPath=Join-Path $Root 'Dossier.html';$configPath=Join-Path $Root 'Gamme-Config.html'
    if(Get-Command Set-UiBusyMessage -ErrorAction SilentlyContinue){Set-UiBusyMessage 'Writing dossier HTML'}
    [IO.File]::WriteAllText($dossierPath,$template.Replace('__TSM_DOSSIER_DATA__',$json),(New-Object Text.UTF8Encoding($false)))
    if([string]::Equals($template,$configTemplate,[StringComparison]::Ordinal)){[IO.File]::Copy($dossierPath,$configPath,$true)}
    else{[IO.File]::WriteAllText($configPath,$configTemplate.Replace('__TSM_DOSSIER_DATA__',$json),(New-Object Text.UTF8Encoding($false)))}
}
function Get-TsmWorkshopOperationAsset {
    param($Operation,[array]$Tools,[hashtable]$AssetByIndex)
    $ix=Get-GammeMatchingToolIndex -Operation $Operation -Tools $Tools
    if($ix -ge 0 -and (Test-TsmStrongCamToolLink $Operation $Tools[$ix]) -and $AssetByIndex.ContainsKey([string]$ix)){return [string]$AssetByIndex[[string]$ix]}
    return ''
}
function Export-TsmWorkshopDocumentation {
    param([string]$Destination,$CamRow,[switch]$Headless)
    $row=if($CamRow){$CamRow}else{Get-SelectedCamRow}
    if($null -eq $row){if($Headless){throw 'Select a CAM first.'};[void][Windows.Forms.MessageBox]::Show('Select one CAM document first.','Workshop documentation');return}
    $inspectionRequest=$null
    if(-not $Headless){
        $dlg=New-Object Windows.Forms.FolderBrowserDialog
        $dlg.Description='Select the folder for the new offline workshop dossier.'
        try{if($dlg.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK){return};$destination=$dlg.SelectedPath}finally{$dlg.Dispose()}
        $answer=[Windows.Forms.MessageBox]::Show('Export source geometry from the selected CAM? Close any active TopSolid command first. STEP only. No CAD data will be edited.','Workshop documentation',[Windows.Forms.MessageBoxButtons]::OKCancel,[Windows.Forms.MessageBoxIcon]::Question)
        if($answer -eq [Windows.Forms.DialogResult]::Cancel){return}
        if(Get-Command Get-TsmDossierInspectionRequest -ErrorAction SilentlyContinue){$inspectionRequest=Get-TsmDossierInspectionRequest ([string]$row.Name)}
    }elseif(-not $Destination){throw 'Destination required.'}
    $root=Join-Path $destination ('Dossier-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
    $oldRows=$script:CamRows;$oldMode=$script:CamExportMode;$oldInspected=$script:CamInspectedRow
    $oldAppearanceCache=$script:TsmExportAppearanceCache;$script:TsmExportAppearanceCache=@{}
    $oldFrameCache=$script:TsmExportFrameCache;$script:TsmExportFrameCache=@{}
    $oldStepCacheContext=$script:TsmExportStepCacheContext;$script:TsmExportStepCacheContext=@{Documents=@{};References=@{};Exporter=$null;Hits=0;Misses=0;Bypassed=0}
    $importWatch=[Diagnostics.Stopwatch]::StartNew()
    $importStages=New-Object 'System.Collections.Generic.List[object]'
    Start-UiBusy 'Reading selected CAM for workshop documentation'
    try{
        # Bypass cached inspection for this fresh documentation snapshot only.
        $script:CamRows=@($row);$script:CamExportMode='Selected';$script:CamInspectedRow=$null
        $data=Get-CamCombinedData
        if(@($data.Documents).Count -ne 1 -or -not (Test-SameCamRow $row $data.Documents[0])){throw 'Selected CAM identity changed; no geometry exported.'}
        $doc=$script:Documents.GetDocument($row.IdObject)
        if($null -eq $doc -or $doc.IsEmpty -or -not $script:Documents.Exists($doc) -or -not $script:CamDocuments.IsCam($doc)){throw 'Selected CAM no longer available.'}
        foreach($name in @('geometry','previews','thumbs')){[void][IO.Directory]::CreateDirectory((Join-Path $root $name))}
        $warnings=New-Object 'System.Collections.Generic.List[string]'
        $step=Get-TsmWorkshopExporter $script:Application @('stp','step')
        if($null -eq $step){$warnings.Add('No licensed STEP exporter found. Native 2D previews and report data remain available.')}
        $exporters=@(Get-TsmWorkshopExporterInventory $script:Application)
        [IO.File]::WriteAllText((Join-Path $root 'Workshop-exporters.json'),(ConvertTo-Json -InputObject $exporters -Depth 6),(New-Object Text.UTF8Encoding($false)))
        $budget=@{Used=0L;Max=100L*1024*1024;Busy=$false}
        $assets=New-Object 'System.Collections.Generic.List[object]';$assetByIndex=@{}
        $importStages.Add([pscustomobject]@{stage='snapshot';elapsed_seconds=[math]::Round($importWatch.Elapsed.TotalSeconds,3)})
        Set-UiBusyMessage 'Exporting visible CAM environment'
        $assets.Add((New-TsmWorkshopAsset -Id 'environment-001' -Group Environment -Label ([string]$row.Name) -Scope 'CAM visible representation; fixture/stock roles and alignment not verified' -Document $doc -Step $step -Root $root -Budget $budget))
        # Keep the operation-linked rows and their asset indices unchanged for the existing Excel template.
        $usedTools=@($data.Tools);$tools=@($usedTools);$usedIds=@{};foreach($u in $usedTools){$usedIds[[string]$u.ElementKey]=$true}
        try{foreach($nativeTool in @($script:CamDocuments.GetTools($doc,$false))){
            $nativeId=[string]$nativeTool.Id
            if($nativeTool.IsEmpty -or $usedIds.ContainsKey($nativeId)){continue}
            if($tools.Count -ge 250){$warnings.Add('Geometry inventory capped at 250 tools; native inventory retained.');break}
            try{$extra=Get-CamToolInfo $nativeTool;if($extra){$tools+=@($extra);$usedIds[$nativeId]=$true}}catch{$warnings.Add('Inventory tool '+$nativeId+': '+$_.Exception.Message)}
        }}catch{$warnings.Add('Full native tool inventory: '+$_.Exception.Message)}
        $camReferenceDocuments=@($script:Documents.GetReferencedDocuments($doc,$true));$camSourceReferences=@(foreach($ref in $camReferenceDocuments){[pscustomobject]@{document=$ref;revision=(Get-TsmWorkshopRevision $ref);pdm_id=[string]$script:Documents.GetPdmObject($ref).Id}})
        $seen=New-Object 'System.Collections.Generic.HashSet[string]';$toolSources=@{};$key=Get-TsmWorkshopDocumentKey $doc;if($key){[void]$seen.Add($key)}
        for($i=0;$i -lt $tools.Count;$i++){
            $tool=$tools[$i];$id='tool-{0:D3}' -f ($i+1);$label=([string]$tool.ToolNumber+' | '+[string]$tool.PdmName).Trim([char[]]' |');$assetByIndex[[string]$i]=$id
            $sourceDoc=$null;$sourceKey=''
            try{if($null -ne $tool.PdmIdObject){$sourceDoc=$script:Documents.GetDocument($tool.PdmIdObject);if($null -ne $sourceDoc -and -not $sourceDoc.IsEmpty){ $sourceKey=Get-TsmWorkshopDocumentKey $sourceDoc;if($sourceKey){[void]$seen.Add($sourceKey)}}}}catch{Write-Log ('Workshop tool document: '+$_.Exception.Message) 'WARN'}
            $resolvedSource=Resolve-TsmWorkshopCamSource -DefaultDocument $sourceDoc -PdmId ([string]$tool.PdmIdObject.Id) -References $camSourceReferences
            $sourceDoc=$resolvedSource.document;$sourceKey=Get-TsmWorkshopRevision $sourceDoc
            Set-UiBusyMessage ('Exporting tool geometry '+($i+1)+'/'+$tools.Count)
            $activeStep=$step;if($budget.Busy){$activeStep=$null}
            if($sourceKey -and $toolSources.ContainsKey($sourceKey)){
                $prior=$toolSources[$sourceKey];$copy=[ordered]@{};foreach($prop in $prior.PSObject.Properties){$copy[$prop.Name]=$prop.Value};$copy.id=$id;$copy.label=$label;if($copy.step_data){$copy.step_source_asset=$prior.id;$copy.step_data=''};$entry=[pscustomobject]$copy
            }else{
                $entry=New-TsmWorkshopAsset -Id $id -Group Tools -Label $label -Scope 'Source tool assembly; not mounted position or stickout' -Document $sourceDoc -Step $activeStep -Root $root -Budget $budget
                if($sourceKey -and $entry.step){$toolSources[$sourceKey]=$entry}
            }

            if($budget.Busy -and -not $entry.step){$entry.detail='Geometry export stopped after active-command error. '+$entry.detail}
            $thumb=Join-Path $root ('thumbs/'+$id+'.png')
            if($entry.preview){[IO.File]::Copy((Join-Path $root $entry.preview),$thumb,$false);$entry.fallback_kind='3D PNG'}
            elseif($null -ne $tool.PdmIdObject -and -not $budget.Busy){$bmp=$null;try{$bmp=Get-PdmPreviewBitmap $tool.PdmIdObject;if($bmp){$bmp.Save($thumb,[Drawing.Imaging.ImageFormat]::Png);$entry.fallback_kind='PDM 2D'}}catch{Write-Log ('Workshop PDM preview: '+$_.Exception.Message) 'WARN'}finally{if($bmp){$bmp.Dispose()}}}
            if(-not $entry.mesh -and (Test-Path -LiteralPath $thumb -PathType Leaf)){
                $bytes=[IO.File]::ReadAllBytes($thumb);if($bytes.Length -le 3MB -and $budget.Used+2*$bytes.Length -lt $budget.Max){$entry.fallback_png='data:image/png;base64,'+[Convert]::ToBase64String($bytes);$budget.Used+=$entry.fallback_png.Length}
            }
            $entry | Add-Member NoteProperty inventory_only ($i -ge $usedTools.Count) -Force
            $entry | Add-Member NoteProperty native_element_id ([string]$tool.ElementKey) -Force
            $entry | Add-Member NoteProperty source_document_id (Get-TsmWorkshopRevision $sourceDoc) -Force
            $entry | Add-Member NoteProperty source_revision_evidence $resolvedSource.evidence -Force
            $assets.Add($entry)
        }
        if(-not $budget.Busy -and $step){
            Set-UiBusyMessage 'Reading selected CAM referenced assemblies'
            $referenceCount=0
            try{
                foreach($refDoc in $camReferenceDocuments){
                    $key=Get-TsmWorkshopDocumentKey $refDoc;if($key -and -not $seen.Add($key)){continue}
                    try{
                        $type=[string]$script:Documents.GetTypeFullName($refDoc)
                        $group=if($type -match 'MachineDocument'){'Machine'}elseif($type -match 'AssemblyDocument|PartSettingDocument|PartDocument'){'References'}else{continue}
                        if(++$referenceCount -gt 80){$warnings.Add('Reference export limit (80) reached; remaining references not exported.');break}
                        $id='reference-{0:D3}' -f $referenceCount
                        $name=[string]$script:Documents.GetName($refDoc)
                        $scope=if($group -eq 'Machine'){'Machine source assembly; no motion or alignment verified'}else{'Source library reference; not a mounted occurrence; hidden by default'}
                        $entry=New-TsmWorkshopAsset -Id $id -Group $group -Label $name -Scope $scope -Document $refDoc -Step $step -Root $root -Budget $budget
                        $entry | Add-Member NoteProperty source_document_id (Get-TsmWorkshopRevision $refDoc) -Force
                        # Native function classification is independent of STEP display names.
                        $entry | Add-Member NoteProperty native_component_role (Get-DocumentComponentRoleFast $refDoc) -Force
                        $assets.Add($entry)
                        if($budget.Busy){break}
                    }catch{$warnings.Add('Reference: '+$_.Exception.Message)}
                }
            }catch{$warnings.Add('Reference enumeration: '+$_.Exception.Message)}
        }
        if($budget.Busy){$warnings.Add('TopSolid reported an active command. Remaining native geometry exports were stopped; dossier is partial.')}

        $importStages.Add([pscustomobject]@{stage='source_geometry';elapsed_seconds=[math]::Round($importWatch.Elapsed.TotalSeconds,3)})
        Set-UiBusyMessage 'Normalizing the shared workshop report rows'
        foreach($operation in @($data.Operations)){
            Set-UiBusyMessage ('Reading native control points for operation '+$operation.Index)
            $usage=Read-TsmOperationDrivenPoints $operation.NativeElement
            $operation | Add-Member NoteProperty NativePointUsage $usage -Force
            Write-Log ('Operation '+$operation.Index+': '+$usage.points.Count+' native control points; complete='+$usage.complete+'; '+($usage.errors -join '; '))
        }
        $book=New-TsmStructuredCamExports -Data $data -OutputRoot $root -RowsOnly
        $runId=[guid]::NewGuid().ToString('N')
        $custom='';$excelBundle=$null
        # VMill consumes the normalized rows and evidence below, not a rendered workbook.
        # Documentation exports still generate the complete workbook as before.
        if(-not $Headless){
        try{
            $templatePath=Get-TsmWorkshopTemplatePath $script:CamTemplateCombo.SelectedItem
            $target=Join-Path $root 'TopSolid-Rapport-Modele.xlsx'
            $excelBundle=New-TsmWorkshopExcelBundle -TemplatePath $templatePath -OutputPath $target -Data $data -ToolRows @($book.ToolRows) -OperationRows @($book.OperationRows) -ImageRoot $root -RunId $runId
        }catch{$warnings.Add('Excel template: '+$_.Exception.Message)}
        }
        if(Test-Path -LiteralPath (Join-Path $root 'TopSolid-Rapport-Modele.xlsx') -PathType Leaf){$custom='TopSolid-Rapport-Modele.xlsx'}
        # Same normalized rows as Excel; no second extraction or ambiguous name joins.
        $operationRows=@(foreach($r in @($book.OperationRows)){
            [pscustomobject]@{index=[string]$r.Index;phase=[string]$r.Phase;program=[string]$r.Programme;name=[string]$r.Operation;part=[string]$r.Piece;wcs=[string]$r.WCS;t=[string]$r.T;tool_name=[string]$r.Outil;component_text=[string]$r.TexteComposants;nose_radius=[string]$r.RayonBec;tool_diameter=[string]$r.DiametreMm;hole_diameter=(ConvertTo-TsmWorkshopNumberOrNull $r.DiametreTrouMm);hole_depth=(ConvertTo-TsmWorkshopNumberOrNull $r.ProfondeurTrouMm);hole_source=[string]$r.SourceGeometrieTrou;vc=[string]$r.VcMMin;rpm=[string]$r.RPM;vf=[string]$r.VfMmMin;f=[string]$r.FMmRev;fz=[string]$r.FzMm;ap=[string]$r.ApMm;ae=[string]$r.AeMm;passes=[string]$r.Passes;coolant=[string]$r.Arrosage;stock=[string]$r.Brut;compensation=[string]$r.MethodeCompensation;correction_diameter=[string]$r.DiametreCorrection;correction_radius=[string]$r.RayonCorrection;compensation_code=[string]$r.CodeCompensation;direction=[string]$r.SensUsinage;state=[string]$r.EtatAJour;control=(@([string]$r.LiaisonOutil,[string]$r.WorkshopWarnings)|Where-Object {$_}) -join ' ; ';asset=[string]$r.WorkshopAsset;offset_parameter_evidence=@($r.OffsetParameterEvidence);native_point_usage=$r.NativePointUsage;correctors=@()}
        })
        $toolRows=@(foreach($r in @($book.ToolRows)){
            [pscustomobject]@{component_text=[string]$r.TexteComposants;native_metadata=$r.NativeMetadata;cam_parameter_rows=@($r.CamParameterRows);pdm_id=[string]$r.PdmId;part_number=[string]$r.Reference;manufacturer_part_number=[string]$r.ReferenceFabricant;complementary_part_number=[string]$r.ReferenceComplementaire;nose_radius=[string]$r.RayonBec;source_stickout=[string]$r.Sortie;holder=[string]$r.PorteOutil;insert=[string]$r.Plaquette;t=[string]$r.T;name=[string]$r.Outil;type=[string]$r.Type;diameter=$r.DiametreMm;cut_length=$r.LongueurCoupeMm;radius=$r.RayonMm;teeth=$r.Dents;shank=$r.QueueMm;tooling=[string]$r.Systeme;manufacturer=[string]$r.Fabricant;reference=(@([string]$r.ReferenceFabricant,[string]$r.Reference)|Where-Object {$_}|Select-Object -Unique) -join ' / ';description=[string]$r.Description;count=$r.NombreOperations;asset=[string]$r.WorkshopAsset}
        })
        $importStages.Add([pscustomobject]@{stage='normalized_rows';elapsed_seconds=[math]::Round($importWatch.Elapsed.TotalSeconds,3)})
        # Additional inventory cards are not operation-linked Excel rows.
        for($i=$usedTools.Count;$i -lt $tools.Count;$i++){
            $t=$tools[$i];$projection=Get-TsmCamPublishedToolProjection ([string]$t.CamParameterText);$toolRows+=@([pscustomobject]@{component_text=[string]$t.ComponentToolText;native_metadata=$t.NativeMetadata;cam_parameter_rows=@($t.CamParameterRows);pdm_id=[string]$t.PdmId;part_number=[string]$t.PartNumber;manufacturer_part_number=[string]$t.ManufacturerPartNumber;complementary_part_number=[string]$t.ComplementaryPartNumber;description=[string]$t.Description;teeth=$t.Teeth;shank=$t.ShankMm;tooling=[string]$t.ToolingSystem;source_stickout=$(if($projection){$projection+' mm'}else{''});t=[string]$t.ToolNumber;name=[string]$t.PdmName;type=[string]$t.ToolType;diameter=$t.DiameterMm;cut_length=$t.CutLengthMm;radius=$t.RadiusMm;manufacturer=[string]$t.Manufacturer;reference=[string]$t.ManufacturerPartNumber;count=0;inventory_only=$true;asset=('tool-{0:D3}' -f ($i+1))})
        }
        foreach($toolRow in $toolRows){
            $asset=@($assets|Where-Object {$_.id -ceq $toolRow.asset})
            if($asset.Count -ne 1){continue}
            try{
                $source=@($camReferenceDocuments|Where-Object {(Get-TsmWorkshopRevision $_) -ceq $asset[0].source_document_id})
                if($source.Count -ne 1){continue}
                $interfaces=@(Get-TsmWorkshopToolInterfaces -Document $source[0] -Asset $asset[0].id)
                $stickout=Resolve-TsmWorkshopStickout -Asset $asset[0] -Tool $toolRow -Interfaces $interfaces -CamRevision (Get-TsmWorkshopRevision $doc)
                $toolRow|Add-Member NoteProperty native_stickout $stickout -Force
            }catch{$warnings.Add('Native stickout '+$toolRow.asset+': '+$_.Exception.Message)}
        }
        [IO.File]::WriteAllText((Join-Path $root 'Workshop-stickout.json'),(ConvertTo-Json -InputObject @($toolRows|ForEach-Object {$_.native_stickout}) -Depth 20),(New-Object Text.UTF8Encoding($false)))
        # All inventory instances retain separate native identities, even when
        # their source PDM document/geometry is shared.
        $metadata=@(for($i=0;$i -lt $tools.Count;$i++){
            $t=$tools[$i]
            [pscustomobject]@{asset=('tool-{0:D3}' -f ($i+1));native_element_id=[string]$t.ElementKey;pdm_id=[string]$t.PdmId;evidence=$t.NativeMetadata}
        })
        [IO.File]::WriteAllText((Join-Path $root 'Workshop-tool-metadata.json'),(ConvertTo-Json -InputObject ([ordered]@{schema='tsm-workshop-tool-metadata/1';tools=$metadata}) -Depth 30),(New-Object Text.UTF8Encoding($false)))
        # Preserve native source publications as a separate reusable evidence file.
        $cutting=@($assets.ToArray()|Where-Object {$_.group -eq 'Tools' -and $_.native_cutting}|ForEach-Object {[ordered]@{asset=$_.id;source_document_id=$_.source_document_id;evidence=$_.native_cutting}})
        [IO.File]::WriteAllText((Join-Path $root 'Workshop-cutting.json'),(ConvertTo-Json -InputObject ([ordered]@{schema='tsm-workshop-cutting/1';tools=$cutting}) -Depth 20 -Compress),(New-Object Text.UTF8Encoding($false)))
        $appearance=@($assets.ToArray()|Where-Object {$_.native_appearance}|ForEach-Object {[ordered]@{asset=$_.id;source_document_id=$_.source_document_id;evidence=$_.native_appearance}})
        [IO.File]::WriteAllText((Join-Path $root 'Workshop-appearance.json'),(ConvertTo-Json -InputObject ([ordered]@{schema='tsm-workshop-appearance/1';assets=$appearance}) -Depth 12 -Compress),(New-Object Text.UTF8Encoding($false)))
        $snapshot=$data.Documents[0]
        $mountEvidence=$null
        if(-not $budget.Busy){try{
            Set-UiBusyMessage 'Reading native attachment inventory and occurrence evidence'
            $mountEvidence=Get-TsmWorkshopMountEvidence -Document $doc -Assets @($assets.ToArray()) -MachineName ([string]$snapshot.Machine)
            try{
                Set-UiBusyMessage 'Reading native tool creation assemblies'
                $nativeMount=Get-TsmWorkshopCreationMounts -Document $doc -Evidence $mountEvidence -Assets @($assets.ToArray()) -Step $step -Root $root -Budget $budget
                $mountEvidence['native_assemblies']=$nativeMount.evidence
                foreach($holderAsset in @($nativeMount.assets)){$assets.Add($holderAsset)}
            }catch{$warnings.Add('Native tool creation assemblies: '+$_.Exception.Message)}
            [IO.File]::WriteAllText((Join-Path $root 'Workshop-mounting.json'),(ConvertTo-Json -InputObject $mountEvidence -Depth 20 -Compress),(New-Object Text.UTF8Encoding($false)))
        }catch{$warnings.Add('Native mounting evidence: '+$_.Exception.Message)}}
        $importStages.Add([pscustomobject]@{stage='tool_metadata_and_mounts';elapsed_seconds=[math]::Round($importWatch.Elapsed.TotalSeconds,3)})
        $setupEvidence=$null
        if(-not $budget.Busy){try{
            Set-UiBusyMessage 'Reading native CAM part, initial stock and operation identities'
            $setupEvidence=Get-TsmWorkshopSetupEvidence -Document $doc
            $setupEvidence|Add-Member NoteProperty setup_assemblies @(Get-TsmSetupAssemblies -Document $doc -Assets @($assets.ToArray())) -Force
            foreach($partAsset in @(Export-TsmFinishedParts -Document $doc -Setup $setupEvidence -Step $step -Root $root -Budget $budget)){$assets.Add($partAsset)}
            foreach($stockAsset in @(Export-TsmBoundResultStock -Document $doc -Setup $setupEvidence -Step $step -Root $root -Budget $budget)){$assets.Add($stockAsset)}
            foreach($initialAsset in @(Export-TsmInitialStocks -Document $doc -Setup $setupEvidence -Step $step -Root $root -Budget $budget)){$assets.Add($initialAsset)}
            [IO.File]::WriteAllText((Join-Path $root 'Workshop-setup.json'),(ConvertTo-Json -InputObject $setupEvidence -Depth 20),(New-Object Text.UTF8Encoding($false)))
            foreach($errorText in $setupEvidence.errors){$warnings.Add('Native setup: '+$errorText)}
        }catch{$warnings.Add('Native setup: '+$_.Exception.Message)}}
        $pointGeometry=$null
        if(-not $budget.Busy){try{
            Set-UiBusyMessage 'Binding native operation points to source publications'
            $pointGeometry=Get-TsmOperationPointGeometry -Document $doc -Assets @($assets.ToArray()) -Operations $operationRows -MountEvidence $mountEvidence
            [IO.File]::WriteAllText((Join-Path $root 'Workshop-point-geometry.json'),(ConvertTo-Json -InputObject $pointGeometry -Depth 20),(New-Object Text.UTF8Encoding($false)))
            foreach($errorText in $pointGeometry.errors){$warnings.Add('Point geometry: '+$errorText)}
        }catch{$warnings.Add('Native point geometry: '+$_.Exception.Message)}}
        if(-not $budget.Busy){try{
            foreach($camAsset in @(Export-TsmCamStickout -Document $doc -Assets @($assets.ToArray()) -Tools $toolRows -Step $step -Root $root -Budget $budget)){$assets.Add($camAsset)}
        }catch{$warnings.Add('Native CAM stickout: '+$_.Exception.Message)}}
        $importStages.Add([pscustomobject]@{stage='setup_and_cam_geometry';elapsed_seconds=[math]::Round($importWatch.Elapsed.TotalSeconds,3)})
        $machineEvidence=$null
        if(-not $budget.Busy){try{
            Set-UiBusyMessage 'Exporting native machine rigid groups, joints and component sources'
            $machineEvidence=Get-TsmVmillMachineEvidence -Document $doc -Step $step -Root $root -Budget $budget -ExportGeometry
            foreach($machineAsset in @($machineEvidence.assets)){$assets.Add($machineAsset)}
            [IO.File]::WriteAllText((Join-Path $root 'Workshop-machine.json'),(ConvertTo-Json -InputObject $machineEvidence -Depth 30),(New-Object Text.UTF8Encoding($false)))
        }catch{$warnings.Add('VMill machine export: '+$_.Exception.Message)}}
        $geometryRows=@(foreach($a in $assets){[pscustomobject]@{Categorie=$a.group;Document=$a.label;Portee=$a.scope;Etat=$a.status;Detail=$a.detail;STEP=$a.step;DiagnosticCouleurs=$a.color_detail;Apercu=$a.preview;ImageOutil=''}})
        $payload=[ordered]@{version='9.19.100';geometry_pipeline='step_only';excel_bundle=$excelBundle;cam_document_id=(Get-TsmWorkshopRevision $doc);mounting=$mountEvidence;run_id=$runId;generated=(Get-Date).ToString('s');cam=[string]$snapshot.Name;project=[string]$data.Project;machine=[string]$snapshot.Machine;parts=@($snapshot.Parts | ForEach-Object {[string]$_});wcs=@($snapshot.WCS | ForEach-Object {[string]$_});entries=@($assets.ToArray());operations=$operationRows;tools=$toolRows;warnings=@($warnings.ToArray());custom_excel=$custom;has_excel=(Test-Path -LiteralPath (Join-Path $root 'TopSolid-CAM-Donnees.xlsx') -PathType Leaf);has_gamme=(Test-Path -LiteralPath (Join-Path $root 'Gamme-Usinage.html') -PathType Leaf)}
        if($inspectionRequest){
            try{$payload['inspection']=New-TsmDossierInspection $inspectionRequest $payload.cam_document_id $root}
            catch{
                $message='Inspection non jointe : '+$_.Exception.Message
                $warnings.Add($message);$payload.warnings=@($warnings.ToArray())
                [void][Windows.Forms.MessageBox]::Show($message,'Gamme de controle')
            }
        }
        $payload['native_setup']=$setupEvidence
        $payload['native_point_geometry']=$pointGeometry
        # Pure data snapshot (no TopSolid objects). Excel refresh can reuse this offline.
        $templateData=[ordered]@{Project=[string]$data.Project;Machines=@($data.Machines | ForEach-Object {[string]$_});Parts=@($data.Parts | ForEach-Object {[string]$_});Documents=@([ordered]@{Name=[string]$snapshot.Name})}
        $excelSource=[ordered]@{schema='tsm-workshop-excel/1';run_id=$runId;cam=[string]$snapshot.Name;data=$templateData;tools=@($book.ToolRows);operations=@($book.OperationRows)}
        [IO.File]::WriteAllText((Join-Path $root 'Workshop-excel-source.json'),(ConvertTo-Json -InputObject $excelSource -Depth 16 -Compress),(New-Object Text.UTF8Encoding($false)))
        # Diagnostic capture only: candidates are not asserted as active offsets or posted D numbers.
        $operationEvidence=[ordered]@{schema='tsm-operation-correctors/1';run_id=$runId;cam_document_id=$payload.cam_document_id;operations=@(foreach($o in $operationRows){[ordered]@{program=$o.program;index=$o.index;asset=$o.asset;correctors=@();native_point_usage=$o.native_point_usage;native_candidates=@($o.offset_parameter_evidence)}})}
        [IO.File]::WriteAllText((Join-Path $root 'Workshop-operation-correctors.json'),(ConvertTo-Json -InputObject $operationEvidence -Depth 12),(New-Object Text.UTF8Encoding($false)))
        $importStages.Add([pscustomobject]@{stage='machine_and_evidence';elapsed_seconds=[math]::Round($importWatch.Elapsed.TotalSeconds,3)})
        if($Headless -and -not $budget.Busy){
            Set-UiBusyMessage 'Reading native CAM trajectories (SI units, no postprocessing)'
            $trajectories=Get-TsmVmillTrajectories -Document $doc
            [IO.File]::WriteAllText((Join-Path $root 'VMill-Trajectories.json'),(ConvertTo-Json -InputObject $trajectories -Depth 25 -Compress),(New-Object Text.UTF8Encoding($false)))
        }
        $importStages.Add([pscustomobject]@{stage='trajectories';elapsed_seconds=[math]::Round($importWatch.Elapsed.TotalSeconds,3)})
        if($machineEvidence){try{[void](Write-TsmVmillPackage -Payload $payload -MachineEvidence $machineEvidence -Root $root)}catch{$warnings.Add('VMill package: '+$_.Exception.Message)}}
        $importStages.Add([pscustomobject]@{stage='assembled_package';elapsed_seconds=[math]::Round($importWatch.Elapsed.TotalSeconds,3)})
        if($Headless){if(-not (Test-Path -LiteralPath (Join-Path $root 'VMill-CAM.json'))){throw 'VMill transfer package missing.'};return $root}
        New-TsmWorkshopHtml -Payload $payload -Root $root
        $manifest=[ordered]@{schema='tsm-workshop/1';cam=[string]$snapshot.Name;cam_pdm_id=[string]$snapshot.PdmId;created=$payload.generated;geometry_scope='Source previews only; no verified mount or collision state';warnings=$payload.warnings;files=@($geometryRows);operations=$operationRows}
        if($payload.Contains('inspection')){$manifest['inspection']=[ordered]@{path='Inspection/Inspection-plan.json';pn=$payload.inspection.pn;document=$payload.inspection.document;revision=$payload.inspection.revision;rows=@($payload.inspection.rows).Count;cap_rows=@($payload.inspection.cap_keys).Count}}
        [IO.File]::WriteAllText((Join-Path $root 'documentation.json'),(ConvertTo-Json -InputObject $manifest -Depth 12),(New-Object Text.UTF8Encoding($false)))
        $stepCount=@($assets | Where-Object {$_.step}).Count
        $script:CamStatus.Text='Workshop dossier: '+$stepCount+'/'+$assets.Count+' STEP entries; conversion in browser.'
        if($Headless){return $root}
        if($stepCount -eq 0){[void][Windows.Forms.MessageBox]::Show('No STEP was saved. See documentation.json and Workshop-exporters.json.','STEP export unavailable')}
        try{Start-Process -FilePath (Join-Path $root 'Gamme-Config.html') -ErrorAction Stop}catch{[void][Windows.Forms.MessageBox]::Show(('Dossier saved: '+$root),'Workshop documentation')}
    }catch{
        $script:CamStatus.Text='Workshop dossier failed: '+$_.Exception.Message
        if($Headless){throw}
        [void][Windows.Forms.MessageBox]::Show(($_.Exception.Message+"`r`nPartial output, if any: "+$root),'Workshop documentation')
    }finally{
        if($Headless -and (Test-Path -LiteralPath $root -PathType Container)){
            try{
                $performance=[ordered]@{schema='vmill-import-performance/1';total_seconds=[math]::Round($importWatch.Elapsed.TotalSeconds,3);stages=@($importStages.ToArray());step_cache=$script:TsmExportStepCacheContext | Select-Object Hits,Misses,Bypassed}
                [IO.File]::WriteAllText((Join-Path $root 'VMill-import-performance.json'),(ConvertTo-Json -InputObject $performance -Depth 6),(New-Object Text.UTF8Encoding($false)))
                Write-Log ('VMill extraction elapsed: '+$performance.total_seconds+' s; stage timings: VMill-import-performance.json')
            }catch{Write-Log ('VMill performance log: '+$_.Exception.Message) 'WARN'}
        }
        if($script:TsmExportStepCacheContext){
            $stats=$script:TsmExportStepCacheContext
            if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('Native STEP cache: '+$stats.Hits+' reused; '+$stats.Misses+' exported; '+$stats.Bypassed+' mutable/unverified definitions bypassed.')}
        }
        $script:TsmExportStepCacheContext=$oldStepCacheContext;$script:TsmExportFrameCache=$oldFrameCache;$script:TsmExportAppearanceCache=$oldAppearanceCache;$script:CamRows=$oldRows;$script:CamExportMode=$oldMode;$script:CamInspectedRow=$oldInspected;Stop-UiBusy}
}
function Open-TsmWorkshopZipInspector {
    if($script:UiBusyActive){return}
    try{Start-Process -FilePath (Join-Path $script:TsmWorkshopDocumentationRoot 'VMILL-ZIP-Inspector.html') -ErrorAction Stop}catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'VMILL ZIP inspector')}
}

# Prepared images are a separate interchange. Only known tool asset IDs may replace images;
# source data, workbook template, formulas and the original previews are never overwritten.
function Write-TsmWorkshopPreparedPng {
    param([string]$Png,[string]$Path)
    if($Png.Length -gt 12000000 -or $Png -notmatch '^data:image/png;base64,([A-Za-z0-9+/=]+)$'){throw 'Invalid or oversized prepared PNG.'}
    $bytes=[Convert]::FromBase64String($Matches[1])
    if($bytes.Length -lt 24 -or [BitConverter]::ToString($bytes,0,8) -ne '89-50-4E-47-0D-0A-1A-0A' -or [BitConverter]::ToString($bytes,12,4) -ne '49-48-44-52'){throw 'Invalid prepared PNG header.'}
    $w=[long]$bytes[16]*16777216+[long]$bytes[17]*65536+[long]$bytes[18]*256+$bytes[19]
    $h=[long]$bytes[20]*16777216+[long]$bytes[21]*65536+[long]$bytes[22]*256+$bytes[23]
    if($w -lt 1 -or $h -lt 1 -or $w -gt 4096 -or $h -gt 4096){throw 'Prepared PNG dimensions outside limit.'}
    [IO.File]::WriteAllBytes($Path,$bytes)
}
function New-TsmWorkshopPreparedExcel {
    param([string]$SourcePath,[string]$ImagesPath,[string]$TemplatePath,[string]$OutputRoot)
    if((Get-Item -LiteralPath $SourcePath).Length -gt 30MB -or (Get-Item -LiteralPath $ImagesPath).Length -gt 150MB){throw 'Prepared exchange exceeds size limit.'}
    $source=Get-Content -LiteralPath $SourcePath -Raw -Encoding UTF8 | ConvertFrom-Json
    $pack=Get-Content -LiteralPath $ImagesPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if($source.schema -ne 'tsm-workshop-excel/1' -or $pack.schema -ne 'tsm-workshop-images/1' -or [string]$source.run_id -notmatch '^[0-9a-f]{32}$' -or $source.run_id -cne $pack.run_id){throw 'Images do not belong to this native Workshop Studio dossier.'}
    if(@($source.tools).Count -gt 1000 -or @($source.operations).Count -gt 20000 -or @($pack.images).Count -gt 1000 -or @($pack.views).Count -gt 31){throw 'Prepared exchange row limit exceeded.'}
    if(Test-Path -LiteralPath $OutputRoot){throw 'Output folder already exists. Select a new output.'}
    $thumbs=Join-Path $OutputRoot 'thumbs';$views=Join-Path $OutputRoot 'Montages';[void][IO.Directory]::CreateDirectory($thumbs);[void][IO.Directory]::CreateDirectory($views)
    $sourceRoot=Split-Path -Parent $SourcePath;$known=@{};$provided=@{}
    foreach($r in @($source.tools)){
        $asset=[string]$r.WorkshopAsset
        if($asset -notmatch '^tool-[0-9]{3,6}$' -or $known.ContainsKey($asset)){throw 'Invalid or duplicate source tool asset.'}
        $known[$asset]=$true;$relative='thumbs/'+$asset+'.png';$old=Join-Path $sourceRoot $relative
        $r.Apercu=''
        if((Test-Path -LiteralPath $old -PathType Leaf) -and (Get-Item -LiteralPath $old).Length -le 8MB){Copy-Item -LiteralPath $old -Destination (Join-Path $OutputRoot $relative);$r.Apercu=$relative}
    }
    foreach($image in @($pack.images)){
        if($null -eq $image){continue};$asset=[string]$image.asset
        if(-not $known.ContainsKey($asset) -or $provided.ContainsKey($asset)){throw 'Unknown or duplicate prepared tool image.'}
        $provided[$asset]=$true
        Write-TsmWorkshopPreparedPng -Png ([string]$image.png) -Path (Join-Path $thumbs ($asset+'.png'))
    }
    foreach($r in @($source.tools)){if($provided.ContainsKey([string]$r.WorkshopAsset)){$r.Apercu='thumbs/'+$r.WorkshopAsset+'.png'}}
    foreach($r in @($source.operations)){$r.ApercuOutil='';$asset=[string]$r.WorkshopAsset;if($known.ContainsKey($asset) -and (Test-Path -LiteralPath (Join-Path $thumbs ($asset+'.png')) -PathType Leaf)){$r.ApercuOutil='thumbs/'+$asset+'.png'}}
    $i=0;$notes=New-Object System.Collections.Generic.List[string]
    foreach($view in @($pack.views)){
        if($null -eq $view){continue};$i++;$filename='Montage-{0:D2}.png' -f $i
        Write-TsmWorkshopPreparedPng -Png ([string]$view.png) -Path (Join-Path $views $filename)
        $notes.Add($filename+' | '+[string]$view.name+' | '+[string]$view.note)
    }
    [IO.File]::WriteAllLines((Join-Path $views 'Vues.txt'),$notes.ToArray(),(New-Object Text.UTF8Encoding($false)))
    $output=Join-Path $OutputRoot 'Gamme-Atelier.xlsx'
    [void](Export-TsmExcelTemplate -TemplatePath $TemplatePath -OutputPath $output -Data $source.data -ToolRows @($source.tools) -OperationRows @($source.operations) -ImageRoot $OutputRoot)
    return $output
}
function Export-TsmWorkshopPreparedExcel {
    if($script:UiBusyActive){return}
    try{$templatePath=Get-TsmWorkshopTemplatePath $script:CamTemplateCombo.SelectedItem}catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Workshop Studio');return}
    $dialog=New-Object Windows.Forms.OpenFileDialog
    try{
        $dialog.Title='Open Workshop-excel-source.json from the original native CAM dossier';$dialog.Filter='Workshop source (Workshop-excel-source.json)|Workshop-excel-source.json|JSON (*.json)|*.json'
        if($dialog.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK){return};$sourcePath=$dialog.FileName
        $dialog.Title='Open the Workshop-images.json downloaded from the prepared HTML';$dialog.Filter='Prepared images (*.json)|*.json';$dialog.FileName=''
        if($dialog.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK){return};$imagesPath=$dialog.FileName
    }finally{$dialog.Dispose()}
    $folder=New-Object Windows.Forms.FolderBrowserDialog;$folder.Description='Select destination for new Excel report and prepared montage PNGs'
    try{if($folder.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK){return};$out=Join-Path $folder.SelectedPath ('Atelier-prepare-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))}finally{$folder.Dispose()}
    try{Start-UiBusy 'Applying prepared images to the existing Excel template';$file=New-TsmWorkshopPreparedExcel -SourcePath $sourcePath -ImagesPath $imagesPath -TemplatePath $templatePath -OutputRoot $out;$script:CamStatus.Text='Excel saved: '+$file;[void][Windows.Forms.MessageBox]::Show(('Excel and montage images saved: '+$out),'Workshop Studio')}catch{[void][Windows.Forms.MessageBox]::Show(($_.Exception.Message+'; partial files, if any: '+$out),'Workshop Studio')}finally{Stop-UiBusy}
}
