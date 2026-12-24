$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'TopSolid-Tools-Manager.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Main script parse error'}
$fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Try-GetPublishingValue'},$true)
. ([scriptblock]::Create($fn.Extent.Text))
function Safe-ElementName($p){return [string]$p.Name}
function Safe-FriendlyName($p){return 'Friendly '+$p.Name}
function Format-RealValue($n,$v){return [string]$v}
function Write-SilentCatch($e){$script:Caught++}
function Assert-Typed($condition,$message){if(-not $condition){throw $message};Write-Host ('PASS '+$message)}
$script:Calls=New-Object 'System.Collections.Generic.List[string]'
$script:Caught=0
$script:Elements=[pscustomobject]@{}
$script:Elements|Add-Member ScriptMethod GetTypeFullName {param($p) $script:Calls.Add('type');if($p.FailType){throw 'type unavailable'};return $p.NativeType}
$script:Parameters=[pscustomobject]@{};$script:Shapes=[pscustomobject]@{};$script:Geo=[pscustomobject]@{}
foreach($kind in @('Shape','Frame','Point','Axis','Plane','Section','Profile','PlanarProfile','Real','Integer','Boolean','Text','Enumeration','UserEnumeration')){
    $service=if($kind -eq 'Shape'){$script:Shapes}elseif($kind -in @('Frame','Point','Axis','Plane','Section','Profile','PlanarProfile')){$script:Geo}else{$script:Parameters}
    $body='$script:Calls.Add(''definition:'+ $kind +''');if($p.Kind -ne '''+$kind+'''){throw ''WRONG TYPE GETTER''};if($p.FailRead){throw ''native read failed''};return [pscustomobject]@{ElementId=[pscustomobject]@{IsEmpty=$false;Name=''native target''}}'
    $service|Add-Member ScriptMethod ('Get'+$kind+'PublishingDefinition') ([scriptblock]::Create('param($p) '+$body))
}
foreach($pair in @(@('RealValue','Real'),@('IntegerValue','Integer'),@('BooleanValue','Boolean'),@('TextValue','Text'),@('EnumerationText','Enumeration'),@('UserEnumerationText','UserEnumeration'))){
    $body='$script:Calls.Add(''value:'+ $pair[1]+''');if($p.Kind -ne '''+$pair[1]+'''){throw ''WRONG VALUE GETTER''};return $p.Value'
    $script:Parameters|Add-Member ScriptMethod ('Get'+$pair[0]) ([scriptblock]::Create('param($p) '+$body))
}
foreach($kind in @('Shape','Frame','Point','Axis','Plane','Section','Profile','PlanarProfile','Real','Integer','Boolean','Text','Enumeration','UserEnumeration')){
    $parameter=if($kind -in @('Real','Integer','Boolean','Text','Enumeration','UserEnumeration')){'Parameter'}else{''}
    $value=switch($kind){'Real'{1.25};'Integer'{7};'Boolean'{$false};default{'native reference'}}
    $p=[pscustomobject]@{Name='Ref';Kind=$kind;NativeType='TopSolid.Kernel.DB.Publishing'+$kind+$parameter+'Entity';Value=$value;FailType=$false;FailRead=$false}
    $script:Calls.Clear();$r=Try-GetPublishingValue $p
    Assert-Typed ($r.Kind -eq $kind -and -not $r.ReadError -and $script:Caught -eq 0) ($kind+' dispatched without wrong-type exceptions')
    Assert-Typed (@($script:Calls|Where-Object {$_ -like 'definition:*'}).Count -eq 1 -and $script:Calls[0] -eq 'type') ($kind+' uses one native type and one matching definition read')
    if($parameter){Assert-Typed ($r.Raw -ceq $value) ($kind+' raw value preserved')}else{Assert-Typed ($r.Target -eq 'native target') ($kind+' target preserved')}
}
$p.NativeType='TopSolid.Future.PublishingUnknownEntity';$script:Calls.Clear();$r=Try-GetPublishingValue $p
Assert-Typed ($r.Kind -eq 'Unknown' -and $r.ReadError -like 'Unsupported*' -and $script:Calls.Count -eq 1) 'unknown types retain diagnostics without probing getters'
$p.FailType=$true;$script:Calls.Clear();$r=Try-GetPublishingValue $p
Assert-Typed ($r.Kind -eq 'Unknown' -and $r.ReadError -match 'type unavailable' -and $script:Calls.Count -eq 1) 'type read failure stops without getter fallback'
$p.FailType=$false;$p.FailRead=$true;$p.Kind='Text';$p.NativeType='TopSolid.Kernel.DB.Parameters.PublishingTextParameterEntity';$script:Calls.Clear();$r=Try-GetPublishingValue $p
Assert-Typed ($r.Kind -eq 'Text' -and $r.ReadError -match 'native read failed' -and $script:Calls.Count -eq 2) 'matching getter failure retains native error without trying other types'
Write-Host 'Typed publishing regression tests PASS (45 assertions; synthetic services).'
