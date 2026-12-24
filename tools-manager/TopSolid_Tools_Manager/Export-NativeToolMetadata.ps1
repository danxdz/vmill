param([string]$TopSolidBin,[string]$OutputPath)
$ErrorActionPreference='Stop'
if(-not (Get-Process -Name TopSolid -ErrorAction SilentlyContinue)){throw 'Open TopSolid and the CAM document first. No application was started or modified.'}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'TopSolid-Tools-Manager.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Tools Manager source parse error'}
# Load definitions only: never launch the Manager UI or execute its write paths.
foreach($fn in @($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst]})){. ([scriptblock]::Create($fn.Extent.Text))}
. (Join-Path $PSScriptRoot 'Modules\Gamme-Export.ps1')
. (Join-Path $PSScriptRoot 'Modules\Spreadsheet-Export.ps1')
$script:LogPath=$null;$script:LogSiteCounts=@{};$script:LogSiteLimit=3
$script:CamToolInfoCache=@{};$script:CamPdmToolCache=@{};$script:PdmNameResolveCache=@{}
$script:ManualToolLinks=@{};$script:CurrentRows=@()
$dll=Find-TopSolidKernelDll -ExplicitBin $TopSolidBin
Add-Type -Path $dll
$designDll=Find-TopSolidDesignDll $dll
if($designDll){Add-Type -Path $designDll}
$camDll=Find-TopSolidCamDll $dll
if(-not $camDll){throw 'TopSolid CAM Automation DLL not found'}
Add-Type -Path $camDll
[TopSolid.Kernel.Automating.TopSolidHost]::Connect('ToolsManager-NativeMetadata-ReadOnly')|Out-Null
foreach($name in @('Application','Pdm','Documents','Entities','Elements','Parameters','Shapes','User','Sketches2D','Visualization3D','Operations')){
    Set-Variable -Name $name -Scope Script -Value ([TopSolid.Kernel.Automating.TopSolidHost]::$name)
}
$script:Geo=[TopSolid.Kernel.Automating.TopSolidHost]::Geometries3D
if(-not (Connect-CamAutomation $true)){throw $script:CamLastError}
$script:Assemblies=$null;$designError=''
if($designDll){try{[TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Connect();$script:Assemblies=[TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Assemblies}catch{$designError=$_.Exception.Message}}
$cams=@()
foreach($doc in @($script:Documents.GetOpenDocuments())){
    if(-not $script:CamDocuments.IsCam($doc)){continue}
    $script:CamToolInfoCache=@{};$script:CamPdmToolCache=@{}
    $items=@();$warnings=@()
    try{
        foreach($tool in @($script:CamDocuments.GetTools($doc,$false))){
            try{
                $info=Get-CamToolInfo $tool
                $items+=@([pscustomobject]@{native_element_id=[string]$tool.Id;name=$info.Name;t=$info.ToolNumber;pdm_id=$info.PdmId;pdm_name=$info.PdmName;part_number=$info.PartNumber;complementary_part_number=$info.ComplementaryPartNumber;manufacturer=$info.Manufacturer;manufacturer_part_number=$info.ManufacturerPartNumber;component_text=$info.ComponentToolText;evidence=$info.NativeMetadata;analysis_error=$info.AnalyzeError})
            }catch{$warnings+=@('Tool '+[string]$tool.Id+': '+$_.Exception.Message)}
        }
    }catch{$warnings+=@('Tool inventory: '+$_.Exception.Message)}
    $cams+=@([pscustomobject]@{document_id=[string]$doc.PdmDocumentId;name=$script:Documents.GetName($doc);tools=$items;warnings=$warnings})
}
if(-not $cams.Count){throw 'No open CAM document found'}
if(-not $OutputPath){$OutputPath=Join-Path $PSScriptRoot ('Native-tool-metadata-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8)+'.json')}
if(Test-Path -LiteralPath $OutputPath){throw 'Output already exists; choose a new path'}
$result=[ordered]@{schema='tsm-native-tool-audit/1';read_only=$true;generated_utc=[DateTime]::UtcNow.ToString('o');design_error=$designError;documents=$cams}
[IO.File]::WriteAllText([IO.Path]::GetFullPath($OutputPath),(ConvertTo-Json -InputObject $result -Depth 30),(New-Object Text.UTF8Encoding($false)))
Write-Host ('Read-only native metadata exported: '+$OutputPath)
