$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot '..\Modules\Drafting-Dimensions.ps1')
. (Join-Path $PSScriptRoot '..\Modules\Drafting-DeepScan.ps1')
# Local-only fixture shaped like TopSolid 7.20 IAnnotations; no TopSolid needed.
function Assert-TsmDraftIdle {}
Add-Type -TypeDefinition @'
namespace TopSolid.Kernel.Automating {
  public struct ElementId { public long Id; public ElementId(long id){Id=id;} }
  public enum ToleranceSymbolType { Flatness, Position }
  public enum ModifierType { None, MaximumMaterial }
  public enum ToleranceZoneType { Linear, Diameter }
  public enum UnitType { None, Length, Angle }
  public struct Real { public double Value { get; set; } public UnitType UnitType { get; set; } }
}
namespace Fixture {
  using TopSolid.Kernel.Automating; using System.Collections.Generic;
  public class Ann {
    public int GetGeometricToleranceTolerancesFrameCount(ElementId e){ return 1; }
    public ToleranceSymbolType? GetGeometricToleranceFrameToleranceSymbolType(ElementId e,int i){ return ToleranceSymbolType.Position; }
    public ToleranceZoneType GetGeometricToleranceFrameToleranceZoneType(ElementId e,int i){ return ToleranceZoneType.Diameter; }
    public Real GetGeometricToleranceFrameToleranceValue(ElementId e,int i){ var r=new Real(); r.Value=0.00005; r.UnitType=UnitType.Length; return r; }
    public ModifierType GetGeometricToleranceFrameModifierType(ElementId e,int i){ return ModifierType.None; }
    public ModifierType GetGeometricToleranceFrameOtherModifierType(ElementId e,int i){ return ModifierType.None; }
    public int GetGeometricToleranceFrameDatumFeatureSystemCount(ElementId e,int i){ return 2; }
    public int GetGeometricToleranceFrameGroupDatumFeatureCount(ElementId e,int i,int g){ return 1; }
    public void GetGeometricToleranceDatumSystemGroupValues(ElementId e,int i,int g,int j,out List<string> outText,out List<ModifierType> outModifiers){ outText=new List<string>{ g==0?"A":"B" }; outModifiers=new List<ModifierType>(); }
  }
}
'@
$svc=New-Object Fixture.Ann
$g=Read-TsmDeepGeometric ([Fixture.Ann]) $svc (New-Object TopSolid.Kernel.Automating.ElementId 7)
$f=$g.frames[0]
if($f.fields.GetGeometricToleranceFrameToleranceSymbolType.value -cne 'Position'){throw 'symbol'}
$v=$f.fields.GetGeometricToleranceFrameToleranceValue.value
if($v.si_value -ne 0.00005 -or $v.unit_type -cne 'Length'){throw ('value '+($v|ConvertTo-Json -Compress))}
$d=@($f.datum_groups|ForEach-Object {$_.members[0].data.value.outText})
if(($d -join ',') -cne 'A,B'){throw ('datums '+($d -join ','))}
'Annotation reflection fixture: OK'
