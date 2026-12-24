//! Functional command-line integration smoke test for the Rust module contracts.
use vmill_geometry_obj::ObjProvider;
use vmill_plugin_api::PluginRegistry;
use vmill_machine_lathe::{descriptor,create};
use vmill_nc::parse;
fn main()->Result<(),Box<dyn std::error::Error>>{
 let mut registry=PluginRegistry::default();registry.register(ObjProvider::descriptor())?;registry.register(descriptor())?;
 println!("VMill v0.6 · {} registered modules",registry.list().len());
 for p in registry.list(){println!("  {} ({:?})",p.id,p.kind);}
 let machine=create();machine.validate()?;
 let src="G21 G90\nG0 X60 Z80\nG1 X40 Z20 F180\nM30";
 let program=parse(src,&machine)?;
 println!("Lathe: {} kinematic nodes, {} validated NC moves",machine.nodes.len(),program.segments.len());
 for m in program.segments{println!("  line {}: X {:.2}→{:.2}, Z {:.2}→{:.2}",m.line,m.from_x,m.to_x,m.from_z,m.to_z);}
 Ok(())
}
