$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'Modules\Gamme-Export.ps1')
. (Join-Path $root 'Modules\Spreadsheet-Export.ps1')
. (Join-Path $root 'Modules\Excel-Template-Export.ps1')
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'TopSolid-Tools-Manager.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Main script parse error'}
foreach($name in @('Get-CamToolParameterRows','Get-CamPdmToolMetadata','Get-CamToolInfo')){
    $fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    . ([scriptblock]::Create($fn.Extent.Text))
}
function Assert-Metadata($Condition,$Message){if(-not $Condition){throw $Message};Write-Host ('PASS '+$Message)}
function Test-IsPdmObjectId($p){return $null -ne $p -and $p.Kind -eq 'Pdm'}
function New-Pdm($id){return [pscustomobject]@{Kind='Pdm';Id=$id;IsEmpty=$false}}
function Write-SilentCatch($e){}
function Write-Log($m,$l){}
$prefix='$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.'
function New-Parameter($path,$value,$label='Identical translated label'){
    [pscustomobject]@{FullName=$prefix+$path;Name=$label;DisplayValue=$value;ElementId=[pscustomobject]@{Id='native-guid';ElementId=[pscustomobject]@{Id=42;DocumentId=[pscustomobject]@{PdmDocumentId='native-revision'}}}}
}
$records=@(
    (New-Parameter 'ComponentInsert2.Manufacturer' 'SECOND'),
    (New-Parameter 'ComponentToolBody.PartNumber' 'BODY-1'),
    (New-Parameter 'ComponentInsert1.Manufacturer' 'FIRST'),
    (New-Parameter 'Manufacturer' 'ASSEMBLY'),
    (New-Parameter 'ComponentInsert2.ManufacturerPartNumber' 'I-2'),
    (New-Parameter 'ComponentInsert1.ManufacturerPartNumber' 'I-1'),
    (New-Parameter 'ComponentAdapter1.ComplementaryPartNumber' 'ONLY-COMPLEMENT')
)
$components=@(Get-TsmCamToolComponents '' $records)
Assert-Metadata ($components.Count -eq 4) 'native path separates interleaved components with identical translated labels'
Assert-Metadata (($components|Where-Object Path -eq 'Insert1').Manufacturer -eq 'FIRST') 'insert one supplier retained'
Assert-Metadata (($components|Where-Object Path -eq 'Insert2').ManufacturerPartNumber -eq 'I-2') 'insert two reference retained'
Assert-Metadata (($components|Where-Object Path -eq 'Adapter1').ComplementaryPartNumber -eq 'ONLY-COMPLEMENT') 'complementary-only component retained'
Assert-Metadata (-not ($components.Manufacturer -contains 'ASSEMBLY')) 'root supplier never leaks into last component'
$rootProperties=Get-TsmCamToolDocumentProperties $records
Assert-Metadata ($rootProperties.Manufacturer -eq 'ASSEMBLY') 'root CAM properties remain scoped separately'
$definition=Get-TsmCamToolDocumentProperties @((New-Parameter 'DefinitionDocument.ManufacturerPartNumber' 'ROOT-REF'),(New-Parameter 'DefinitionDocument.ErpPartNumber' 'ERP-REF'))
Assert-Metadata ($definition.ManufacturerPartNumber -eq 'ROOT-REF' -and $definition.ComplementaryPartNumber -eq 'ERP-REF') 'live DefinitionDocument and ErpPartNumber paths normalize without localized labels'
$conflicts=@(Get-TsmCamToolComponents '' @((New-Parameter 'ComponentInsert1.Manufacturer' 'A'),(New-Parameter 'ComponentInsert1.Manufacturer' 'B')))
Assert-Metadata (-not $conflicts[0].Manufacturer -and $conflicts[0].Evidence.Count -eq 2) 'conflicting properties preserve evidence without choosing a supplier'
$componentText=Get-TsmCamToolComponentText '' $records
$refs=Get-TsmWorkshopReference ([pscustomobject]@{TexteComposants=$componentText})
Assert-Metadata ($refs -match 'I-1' -and $refs -match 'I-2') 'Excel references retain both inserts rather than the first only'
Assert-Metadata ($refs -match 'ONLY-COMPLEMENT' -and $refs -match 'BODY-1') 'Excel retains component PDM and complementary-only references'
$functionTool=[pscustomobject]@{PdmName='Assembly';Manufacturer='ROOT';PartNumber='ROOT-PN';PdmFunctionText='';ComponentToolText="COMPONENT: Insert | CAM Insert1`nCOMPONENT MANUFACTURER: INSERT-MAKER`nCOMPONENT MANUFACTURER PN: INSERT-PN`nFUNCTION: Cutter <cutter>`n    Diameter   Real = 10 mm"}
$functionRows=@(Get-TsmFunctionRows $functionTool)
Assert-Metadata ($functionRows[0].Fabricant -eq 'INSERT-MAKER' -and $functionRows[0].ReferenceFabricant -eq 'INSERT-PN' -and -not $functionRows[0].Reference) 'component function rows never inherit assembly supplier references'

$script:Pdm=[pscustomobject]@{}
foreach($field in @('Name','PartNumber','ComplementaryPartNumber','Manufacturer','ManufacturerPartNumber','Description','Comment')){
    # Concrete mock methods so PDM identity is independently checked by values.
    $method='Get'+$field
    $script:Pdm | Add-Member ScriptMethod $method ([scriptblock]::Create("param(`$p) return '$field-' + `$p.Id"))
}
$script:Pdm | Add-Member ScriptMethod GetManufacturerPartNumber {param($p) if($p.Id -eq 3){throw 'Supplier field denied'};return 'MPN-'+$p.Id} -Force
$props=Get-TsmPdmToolProperties (New-Pdm 3)
Assert-Metadata ($props.PartNumber -eq 'PartNumber-3' -and $props.ReadErrors.Count -eq 1) 'one failed PDM property does not discard other properties'

$script:Documents=[pscustomobject]@{}
$script:Documents|Add-Member ScriptMethod GetDocument {param($p) [pscustomobject]@{Id=$p.Id;PdmDocumentId=('rev-'+$p.Id);IsEmpty=$false}}
$script:Documents|Add-Member ScriptMethod GetPdmObject {param($d) New-Pdm $d.Id}
$script:Assemblies=[pscustomobject]@{}
$script:Assemblies|Add-Member ScriptMethod IsAssembly {param($d) return $d.Id -in @(1,2)}
$script:Assemblies|Add-Member ScriptMethod GetParts {param($d)
    if($d.Id -eq 1){return @([pscustomobject]@{Id=11;Target=2},[pscustomobject]@{Id=12;Target=2})}
    if($d.Id -eq 2){return @([pscustomobject]@{Id=21;Target=3})}
    return @()
}
$script:Assemblies|Add-Member ScriptMethod GetOccurrenceDefinition {param($o) [pscustomobject]@{Id=$o.Target;PdmDocumentId=('rev-'+$o.Target);IsEmpty=$false}}
$script:AnalyzeCount=0
function New-DocumentRow($p,$path){[pscustomobject]@{Role='Cutter';ToolType='Mill';FullFunctionText='';FullParameterText='';AnalyzeError='';AssemblyText='';CuttingDiameterMm=10;CuttingLengthMm=20;CornerRadiusMm=$null;Teeth=4;ShankDiameterMm=10;ToolingSystem='';Description='Native tool'}}
function Analyze-DocumentRow($r){$script:AnalyzeCount++}
$tree=Get-TsmToolAssemblyComponents (New-Pdm 1)
Assert-Metadata ($tree.Components.Count -eq 4 -and $script:AnalyzeCount -eq 2) 'repeated assembly occurrences preserved while definitions analyzed once'
Assert-Metadata (@($tree.Components|Where-Object {$_.Properties.PdmId -eq '3'}).Count -eq 2) 'nested cutter properties retained per occurrence'
Assert-Metadata (-not $tree.Complete) 'component property failures mark partial extraction'
$limited=Get-TsmToolAssemblyComponents (New-Pdm 1) -Limit 1
Assert-Metadata (-not $limited.Complete -and $limited.Components.Count -eq 1) 'bounded traversal reports truncation'
$script:Assemblies|Add-Member ScriptMethod GetParts {param($d) @([pscustomobject]@{Id=99;Target=1})} -Force
$cyclic=Get-TsmToolAssemblyComponents (New-Pdm 1)
Assert-Metadata (-not $cyclic.Complete -and $cyclic.Warnings[0] -match 'Cyclic') 'cyclic references terminate with evidence'

$script:CamParameters=[pscustomobject]@{}
$script:CamParameters|Add-Member ScriptMethod GetLocalizedName {param($p) $p.Name}
$script:CamParameters|Add-Member ScriptMethod GetFullName {param($p) $p.FullName}
$script:CamParameters|Add-Member ScriptMethod GetName {param($p) ($p.FullName -split '\.')[-1]}
$script:CamParameters|Add-Member ScriptMethod ToStringValue {param($p) $p.DisplayValue}
$script:CamParameters|Add-Member ScriptMethod ToInvariantStringValue {param($p) throw 'Unsupported invariant read'}
$script:CamParameters|Add-Member ScriptMethod GetType {param($p) 'Text'} -Force
$script:CamTools=[pscustomobject]@{Rows=@((New-Parameter 'PocketDescription' '17' 'Pocket'),(New-Parameter 'ComponentInsert1.Manufacturer' 'FIRST'),(New-Parameter 'Manufacturer' 'ASSEMBLY'))}
$script:CamTools|Add-Member ScriptMethod GetParameters {param($t) $this.Rows}
$script:CamTools|Add-Member ScriptMethod GetPdmId {param($t) New-Pdm 3}
$parameters=@(Get-CamToolParameterRows ([pscustomobject]@{Id=7}))
Assert-Metadata ($parameters.Count -eq 3 -and $parameters[1].FullName -match 'ComponentInsert1') 'native CAM names survive translated labels'
Assert-Metadata ($parameters[1].OwnerElementId -eq '42' -and $parameters[1].OwnerDocumentId -eq 'native-revision' -and $parameters[1].OwnerExtendedId -eq 'native-guid') 'parameter ownership retains native revision, element ID and extended GUID'
Assert-Metadata ($parameters[1].ReadErrors.Count -eq 1 -and $parameters[1].DisplayValue -eq 'FIRST') 'optional getter failure retains readable value and error'
# The native unclassified provider flag must remain present without calling its crashing formatter.
$savedRows=$script:CamTools.Rows
$script:CamTools.Rows=@(New-Parameter 'DefinitionDocument.NotAllowedForMachining' '')
$script:CamParameters|Add-Member ScriptMethod GetType {param($p) 'Unclassified'} -Force
$flag=@(Get-CamToolParameterRows ([pscustomobject]@{Id=7}))[0]
Assert-Metadata ($flag.FullName -eq ($prefix+'DefinitionDocument.NotAllowedForMachining') -and $flag.ReadErrors.Count -eq 0 -and $flag.UnavailableGetters.Count -eq 1) 'unclassified provider flag preserved without invoking faulty invariant formatter'
$script:CamTools.Rows=$savedRows
$script:CamParameters|Add-Member ScriptMethod GetType {param($p) 'Text'} -Force
function Get-CamElementCacheKey($id){[string]$id.Id}
function Resolve-CamPdmObjectId($p){return $p}
function Safe-PdmName($p){return 'Tool-'+$p.Id}
function Safe-PartNumber($p){return ''}
function Safe-Manufacturer($p){return ''}
function Safe-ManufacturerPartNumber($p){return ''}
function Safe-CamName($p){return 'Mounted tool'}
$script:CamToolInfoCache=@{};$script:CamPdmToolCache=@{}
$info=Get-CamToolInfo ([pscustomobject]@{Id=7})
Assert-Metadata (-not $info.ToolNumber) 'pocket number is never substituted for T number'
$script:CamTools.Rows=@((New-Parameter 'PocketDescription' 'T 17' 'Pocket'))
$script:CamToolInfoCache=@{}
$positionInfo=Get-CamToolInfo ([pscustomobject]@{Id=8})
Assert-Metadata ($positionInfo.ToolNumber -eq '17' -and $positionInfo.NativeMetadata.LogicalPosition -eq 'T 17') 'explicit native T label retained with its logical-position source'
Assert-Metadata ($info.PartNumber -eq 'PartNumber-3' -and $info.ComplementaryPartNumber -eq 'ComplementaryPartNumber-3') 'PDM references survive CAM tool normalization'
Assert-Metadata ($info.NativeMetadata.CamComponents[0].Manufacturer -eq 'FIRST') 'structured component supplier reaches tool result'
Assert-Metadata ($info.NativeMetadata.Pdm.Properties.ReadErrors.Count -eq 1) 'PDM read error survives full tool normalization'
$info|Add-Member NoteProperty OperationCount 0
$info|Add-Member NoteProperty MountedName 'Mounted tool'
$data=[pscustomobject]@{Tools=@($info);Operations=@();Documents=@();Project='Test'}
$book=New-TsmStructuredCamExports -Data $data -OutputRoot $env:TEMP -RowsOnly
Assert-Metadata ($book.ToolRows[0].ReferenceComplementaire -eq 'ComplementaryPartNumber-3') 'complementary reference survives report normalization'
Assert-Metadata ($book.ToolRows[0].NativeMetadata.CamParameters.Count -eq 3) 'complete native evidence survives report normalization'
$roundtrip=$book.ToolRows[0].NativeMetadata|ConvertTo-Json -Depth 30|ConvertFrom-Json
Assert-Metadata ($roundtrip.Pdm.Properties.ReadErrors.Count -eq 1) 'portable JSON round trip preserves read failures'
Write-Host 'Native tool metadata tests PASS (synthetic Automation services; no native writes).'
