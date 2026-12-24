//! Geometry-provider boundary: retain exact B-rep ownership behind the provider.
//! Meshes are display data and cannot answer analytic CAD queries.
use vmill_core::Vec3;

#[derive(Clone,Debug,PartialEq,Eq)]
pub enum ReferenceKind { MeshFace, PlanarFace, CylindricalFace, Edge, Vertex, DatumAxis, DatumPlane }
#[derive(Clone,Debug)]
pub struct GeometryReference {pub id:String,pub kind:ReferenceKind,pub stable_across_edits:bool}
#[derive(Clone,Debug)]
pub struct Triangle(pub u32,pub u32,pub u32);
/// `provider_handle` is an opaque in-process reference, not a serialized project shape.
/// Persist original STEP files and re-import to restore geometry in a future session.
#[derive(Clone,Debug)]
pub struct GeometryAsset {
 pub name:String,
 pub provider_handle:Option<String>,
 pub vertices:Vec<Vec3>,
 pub triangles:Vec<Triangle>,
 pub references:Vec<GeometryReference>,
 pub exact_brep:bool
}
#[derive(Clone,Copy,Debug,PartialEq,Eq)]
pub enum GeometryCapability { DisplayMesh, StepImport, AnalyticFaces, Intersection, Boolean }
#[derive(Clone,Debug)]
pub enum AnalyticSurface {
 Plane{origin:Vec3,normal:Vec3},
 Cylinder{origin:Vec3,axis:Vec3,radius_mm:f64},
 Other
}
#[derive(Clone,Debug)]
pub struct GeometryError(pub String);
impl std::fmt::Display for GeometryError {fn fmt(&self,f:&mut std::fmt::Formatter<'_>)->std::fmt::Result{write!(f,"{}",self.0)}}
impl std::error::Error for GeometryError {}

pub trait GeometryProvider: Send+Sync {
 fn id(&self)->&'static str;
 fn supports(&self,capability:GeometryCapability)->bool;
 fn import(&self,filename:&str,contents:&[u8])->Result<GeometryAsset,GeometryError>;
 /// Exact face queries must fail closed when unsupported or reference has changed.
 fn analytic_surface(&self,_asset:&GeometryAsset,_face_id:&str)->Result<AnalyticSurface,GeometryError>{
    Err(GeometryError(format!("{} has no analytic surface query",self.id())))
 }
 fn axis_plane_intersections(&self,_asset:&GeometryAsset,_axis_reference:&str,_plane_reference:&str)->Result<Vec<Vec3>,GeometryError>{
    Err(GeometryError(format!("{} has no B-rep intersection operation",self.id())))
 }
}
