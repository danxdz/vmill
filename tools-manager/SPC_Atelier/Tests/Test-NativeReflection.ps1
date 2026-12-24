$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\Modules\Drafting-Dimensions.ps1')
# Local-only reflection fixture: no TopSolid assembly or connection needed.
function Assert-TsmDraftIdle {}
Add-Type -TypeDefinition @'
public static class SpcReflectionFixture {
    public static string Read(string key) { return key; }
    public static void ReadOut(string key, int index, out string value) { value = key + ":" + index; }
}
'@
$key=@('native-property' | Select-Object -First 1)[0]
$method=[SpcReflectionFixture].GetMethod('Read')
$a=[object[]]@($key)
if((Invoke-TsmDraftGetter $method $null $a) -cne 'native-property'){throw 'String reflection failed'}
$method=[SpcReflectionFixture].GetMethod('ReadOut')
$a=[object[]]@($key, 3, $null)
[void](Invoke-TsmDraftGetter $method $null $a)
if($a[2] -cne 'native-property:3'){throw 'By-ref output was lost'}
Write-Host 'Native reflection fixture: OK'
