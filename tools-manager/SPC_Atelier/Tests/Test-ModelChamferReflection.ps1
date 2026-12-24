$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
. (Join-Path $PSScriptRoot '..\Modules\Drafting-Dimensions.ps1')
. (Join-Path $PSScriptRoot '..\Modules\Drafting-ModelChamfers.ps1')
# Local-only fixture shaped like TopSolid 7.20 IShapes / IDraftings; no TopSolid needed.
function Assert-TsmDraftIdle {}
Add-Type -TypeDefinition @'
namespace TopSolid.Kernel.Automating {
  using System.Collections.Generic;
  public struct ElementId { public long Id; public ElementId(long id){Id=id;} }
  public struct DocumentId { public string PdmDocumentId; public bool IsEmpty { get { return PdmDocumentId==null; } } }
  public struct ItemLabel { public int Id; }
  public struct ElementItemId { public ElementId ElementId; public ItemLabel ItemLabel; public ElementItemId(long e,int i){ElementId=new ElementId(e);ItemLabel=new ItemLabel();ItemLabel.Id=i;} }
  public struct Point3D { public double X,Y,Z; public Point3D(double x,double y,double z){X=x;Y=y;Z=z;} }
  public struct Direction3D { public double X,Y,Z; public Direction3D(double x,double y,double z){X=x;Y=y;Z=z;} }
  public struct Plane3D { public Point3D Origin; public Direction3D Normal { get; set; } }
  public enum SurfaceType { None, Plane, Cone }
  public enum CurveType { None, Line, Circle }
  public enum ShapeType { None, Solid }
  public class IShapes {
    public List<ElementId> GetShapes(DocumentId d){ return new List<ElementId>{ new ElementId(1) }; }
    public ShapeType GetShapeType(ElementId e){ return ShapeType.Solid; }
    public List<ElementItemId> GetFaces(ElementId e){ return new List<ElementItemId>{ new ElementItemId(1,1), new ElementItemId(1,9) }; }
    public SurfaceType GetFaceSurfaceType(ElementItemId f){ return f.ItemLabel.Id==1 ? SurfaceType.Plane : SurfaceType.Cone; }
    public void GetFacePlaneSurface(ElementItemId f, out Plane3D p){ p=new Plane3D(); p.Normal=new Direction3D(0,0,1); }
    public List<ElementItemId> GetFaceConnectedFaces(ElementItemId f){ return new List<ElementItemId>{ new ElementItemId(1,2) }; }
    public List<ElementItemId> GetFaceEdges(ElementItemId f){ return f.ItemLabel.Id==1 ? new List<ElementItemId>{ new ElementItemId(1,100) } : new List<ElementItemId>{ new ElementItemId(1,200) }; }
    public CurveType GetEdgeCurveType(ElementItemId e){ return e.ItemLabel.Id==100 ? CurveType.Line : CurveType.Circle; }
    public void GetEdgeVertices(ElementItemId e, out ElementItemId a, out ElementItemId b){ a=new ElementItemId(1,300); b=new ElementItemId(1,301); }
    public Point3D GetVertexPoint(ElementItemId v){ return v.ItemLabel.Id==300 ? new Point3D(0,0,0) : new Point3D(0.02,0,0); }
    public void GetEdgeCircleCurve(ElementItemId e, out Plane3D p, out double r){ p=new Plane3D(); p.Origin=new Point3D(0,0,0.001); p.Normal=new Direction3D(0,0,1); r=0.01; }
  }
  public static class TopSolidHost { public static IShapes Shapes = new IShapes(); }
}
namespace Fixture {
  using TopSolid.Kernel.Automating;
  public class Draftings { public ElementId GetMainProjectionSet(DocumentId d, out DocumentId src, out ElementId rep){ src=new DocumentId(); src.PdmDocumentId="PART_0_1"; rep=new ElementId(5); return new ElementId(4); } }
  public class Docs { public bool IsDirty(DocumentId d){ return false; } }
}
'@
$script:DAType=@{'TopSolid.Kernel.Automating.IShapes'=[TopSolid.Kernel.Automating.IShapes]}
$report=[ordered]@{warnings=@()};$record=[ordered]@{}
Read-TsmModelChamferEvidence -Report $report -Record $record -Drafting (New-Object TopSolid.Kernel.Automating.DocumentId) -Docs (New-Object Fixture.Docs) -Dirty ([Fixture.Docs].GetMethod('IsDirty')) -Ds (New-Object Fixture.Draftings) -DraftingType ([Fixture.Draftings])
$ev=$record.model_geometry
if($ev.status -cne 'read'){throw ('status '+$ev.status+' '+($ev.warnings -join ';'))}
if($ev.source.pdm_document_id -cne 'PART_0_1'){throw 'source'}
$p=$ev.faces[0];$c=$ev.faces[1]
function Assert-Vector($actual,[double[]]$expected){
    if($null -eq $actual -or @($actual).Count -ne $expected.Count){throw 'vector length'}
    for($i=0;$i -lt $expected.Count;$i++){
        $v=[double]$actual[$i];if([double]::IsNaN($v) -or [double]::IsInfinity($v) -or [Math]::Abs($v-$expected[$i]) -gt 1e-12){throw ('vector coordinate '+$i)}
    }
}
if($p.surface -cne 'Plane'){throw 'plane'}
Assert-Vector $p.normal @(0,0,1)
if($p.edges[0].key -cne '1:100'){throw 'line key'}
Assert-Vector $p.edges[0].p0 @(0,0,0)
Assert-Vector $p.edges[0].p1 @(0.02,0,0)
if($c.surface -cne 'Cone' -or $c.edges[0].circle.radius -ne 0.01){throw 'circle'}
Assert-Vector $c.edges[0].circle.origin @(0,0,0.001)
if($ev.enum_values.SurfaceType -notcontains 'Cone'){throw 'enum'}
'Model chamfer reflection fixture: OK'
