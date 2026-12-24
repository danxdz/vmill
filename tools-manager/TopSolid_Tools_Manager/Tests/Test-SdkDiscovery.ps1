$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$tokens=$null;$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'TopSolid-Tools-Manager.ps1'),[ref]$tokens,[ref]$parseErrors)
if($parseErrors.Count){throw 'Source parser errors'}
foreach($name in @('Find-TopSolidKernelDll','Find-TopSolidDesignDll')){
 $fn=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq $name})[0]
 . ([scriptblock]::Create($fn.Extent.Text))
}
$kernel=Find-TopSolidKernelDll
if($kernel -match '[\\/]TopSolid (?:Update|Diagnostics[^\\/]*)[\\/]'){throw 'Utility SDK selected instead of full installation'}
$design=Find-TopSolidDesignDll $kernel
if(-not $design -or (Split-Path $kernel) -ne (Split-Path $design)){throw 'Kernel/Design installation mismatch'}
if((Find-TopSolidKernelDll -ExplicitBin (Split-Path $kernel)) -ne $kernel){throw 'Explicit SDK path changed'}
Write-Host ('PASS default discovery selects full installation; matching CAD Design; explicit path retained: '+$kernel)
