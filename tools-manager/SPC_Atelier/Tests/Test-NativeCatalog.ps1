$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot '..\Modules\Drafting-TypeCatalog.ps1')
Add-Type -TypeDefinition @'
namespace SpcCatalogFixture {
    public enum Sample : int { Unknown=-1, Flatness=3, Alias=3, Parallelism=8 }
    public interface IReader { void Read(int id, out string value); }
    public class Element { public int Id { get; set; } }
}
'@
$catalog=Get-TsmNativeApiCatalog @([SpcCatalogFixture.Sample].Assembly)
if($catalog.status -ne 'complete'){throw 'API reflection catalog is partial.'}
$types=$catalog.assemblies[0].types
$e=@($types|Where-Object {$_.full_name -ceq 'SpcCatalogFixture.Sample'})[0]
if($e.kind -cne 'enum' -or $e.enum_values.Count -ne 4){throw 'Enum names missing.'}
if(@($e.enum_values|Where-Object {$_.name -ceq 'Unknown' -and $_.numeric_value -ceq '-1'}).Count -ne 1){throw 'Signed enum value lost.'}
if(@($e.enum_values|Where-Object {$_.numeric_value -ceq '3'}).Count -ne 2){throw 'Enum aliases lost.'}
$i=@($types|Where-Object {$_.full_name -ceq 'SpcCatalogFixture.IReader'})[0]
$m=@($i.methods|Where-Object {$_.name -ceq 'Read'})[0]
if(-not $m.parameters[1].out -or -not $m.parameters[1].by_ref){throw 'Out parameter metadata lost.'}
$registry=@{};$element=New-Object SpcCatalogFixture.Element;$element.Id=202
$list=[ordered]@{status='read';elements=@($element)}
$a=Add-TsmCatalogMembership $list $registry 'GetElements' ''
$b=Add-TsmCatalogMembership $list $registry 'GetAnnotations' '153'
if($registry.Count -ne 1 -or $registry['202'].sources.Count -ne 2 -or -not $registry['202'].annotation -or $registry['202'].view_ids[0] -cne '153'){throw 'Native source membership lost.'}
if($a.ids[0] -cne '202' -or $b.ids[0] -cne '202'){throw 'Element ID lost.'}
Write-Host 'Native catalog metadata fixture: OK'
