//! Real loadable mesh geometry provider. OBJ is a display format, not a STEP/B-rep implementation.
use vmill_core::Vec3;
use vmill_geometry_api::{GeometryAsset,GeometryCapability,GeometryError,GeometryProvider,GeometryReference,ReferenceKind,Triangle};
use vmill_plugin_api::{API_MAJOR,PluginDescriptor,PluginKind};
pub struct ObjProvider;
impl ObjProvider {
 pub fn descriptor()->PluginDescriptor{PluginDescriptor{id:"geometry.obj",api_major:API_MAJOR,kind:PluginKind::Geometry,version:"0.6.0",description:"OBJ mesh import; no analytic topology"}}
}
impl GeometryProvider for ObjProvider {
 fn id(&self)->&'static str{"geometry.obj"}
 fn supports(&self,c:GeometryCapability)->bool{c==GeometryCapability::DisplayMesh}
 fn import(&self,name:&str,data:&[u8])->Result<GeometryAsset,GeometryError>{
   if !name.to_ascii_lowercase().ends_with(".obj"){return Err(GeometryError("OBJ provider only accepts .obj; STEP requires a B-rep adapter".into()));}
   let text=std::str::from_utf8(data).map_err(|_|GeometryError("not UTF-8 OBJ".into()))?;
   let mut vertices=Vec::<Vec3>::new();let mut triangles=Vec::<Triangle>::new();
   for (line,s) in text.lines().enumerate(){let mut parts=s.split_whitespace();let Some(tag)=parts.next() else{continue;};
    if tag=="v" {let nums:Vec<_>=parts.take(3).map(|p|p.parse::<f64>()).collect();
      if nums.len()!=3||nums.iter().any(|n|n.is_err()){return Err(GeometryError(format!("line {}: invalid vertex",line+1)));}
      let p=Vec3(*nums[0].as_ref().unwrap(),*nums[1].as_ref().unwrap(),*nums[2].as_ref().unwrap());
      if !p.finite(){return Err(GeometryError("nonfinite OBJ vertex".into()));}vertices.push(p);
    }else if tag=="f"{
      let mut inds=Vec::new();for word in parts {let raw=word.split('/').next().unwrap_or("");let idx=raw.parse::<usize>().map_err(|_|GeometryError(format!("line {}: invalid face index",line+1)))?;
        if idx==0||idx>vertices.len(){return Err(GeometryError(format!("line {}: missing face vertex",line+1)));}inds.push((idx-1) as u32);
      }
      if inds.len()<3{return Err(GeometryError(format!("line {}: face needs 3 vertices",line+1)));}
      for j in 1..(inds.len()-1){triangles.push(Triangle(inds[0],inds[j],inds[j+1]));}
    }
   }
   if triangles.is_empty(){return Err(GeometryError("OBJ has no triangles".into()));}
   let references=(0..triangles.len()).map(|n|GeometryReference{id:format!("mesh-triangle-{}",n+1),kind:ReferenceKind::MeshFace,stable_across_edits:false}).collect();
   Ok(GeometryAsset{name:name.into(),provider_handle:None,vertices,triangles,references,exact_brep:false})
 }
}
#[cfg(test)]mod tests{use super::*;
 #[test]fn obj_quad_is_two_triangles(){let p=ObjProvider;let data=b"v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nf 1 2 3 4\n";let a=p.import("part.obj",data).unwrap();assert_eq!(a.triangles.len(),2);assert!(!a.exact_brep);assert!(a.references.iter().all(|r|!r.stable_across_edits));}
 #[test]fn rejects_fake_step(){let p=ObjProvider;assert!(p.import("part.step",b"ISO-10303").is_err());assert!(!p.supports(GeometryCapability::AnalyticFaces));}
}
