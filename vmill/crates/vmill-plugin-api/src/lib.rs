//! Registration contract for statically linked modules (not a stable native DLL ABI).
use std::collections::BTreeMap;
pub const API_MAJOR: u16=1;
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PluginKind { Geometry, Machine, Nc, Cam, Simulator, Workbench }
#[derive(Clone, Debug)]
pub struct PluginDescriptor {pub id:&'static str,pub api_major:u16,pub kind:PluginKind,pub version:&'static str,pub description:&'static str}
#[derive(Default,Debug)]
pub struct PluginRegistry {plugins:BTreeMap<&'static str,PluginDescriptor>}
impl PluginRegistry {
 pub fn register(&mut self,p:PluginDescriptor)->Result<(),String> {
   if p.api_major!=API_MAJOR {return Err(format!("{} requires incompatible API {}",p.id,p.api_major));}
   if p.id.is_empty() || self.plugins.contains_key(p.id){return Err(format!("duplicate/invalid plugin ID {}",p.id));}
   self.plugins.insert(p.id,p);Ok(())
 }
 pub fn find(&self,id:&str)->Option<&PluginDescriptor>{self.plugins.get(id)}
 pub fn list(&self)->Vec<&PluginDescriptor>{self.plugins.values().collect()}
}
#[cfg(test)]mod tests {use super::*;
 #[test]fn rejects_wrong_api(){let mut r=PluginRegistry::default();assert!(r.register(PluginDescriptor{id:"x",api_major:2,kind:PluginKind::Geometry,version:"1",description:""}).is_err());}
 #[test]fn rejects_duplicate(){let mut r=PluginRegistry::default();let p=PluginDescriptor{id:"p",api_major:1,kind:PluginKind::Machine,version:"1",description:""};r.register(p.clone()).unwrap();assert!(r.register(p).is_err());}
}
