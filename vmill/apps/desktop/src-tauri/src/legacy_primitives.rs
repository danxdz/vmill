//! Original browser primitive geometry, explicitly separate from STEP/B-Rep sources.
use super::cad::{Display,Face,Edge,Vertex,Source};
use serde_json::Value;
pub(super) const PREFIX:&str="VMILL_BROWSER_PRIMITIVE/1\n";
pub(super) fn source(id:&str,geometry:&Value,color:&Value)->Result<Source,String>{
    let data=serde_json::json!({"geometry":geometry,"color":color});
    let source=Source{name:format!("{id}.vmill-primitive.json"),step:format!("{PREFIX}{}",serde_json::to_string(&data).map_err(|e|e.to_string())?)};
    display(&source.step)?;Ok(source)
}
pub(super) fn display(text:&str)->Result<Display,String>{
    if text.len()>100_000{return Err("Browser primitive definition too large".into());}
    let raw=text.strip_prefix(PREFIX).ok_or("Missing browser primitive source marker")?;
    let data:Value=serde_json::from_str(raw).map_err(|e|e.to_string())?;let g=&data["geometry"];
    let color=data["color"].as_str().filter(|s|s.len()==7&&s.starts_with('#')&&s.as_bytes()[1..].iter().all(|c|c.is_ascii_hexdigit())).map(str::to_owned);
    let mut d=Display{schema:1,provider:"legacy-browser-primitive".into(),faces:vec![],feature_edges:vec![],edges:vec![],vertices:vec![],solid_count:1,warnings:vec!["Original browser primitive; not an imported STEP/B-Rep shape.".into()]};
    let dimension=|v:&Value|->Result<f64,String>{let x=v.as_f64().ok_or("Missing primitive dimension")?;if x.is_finite()&&x>0.0&&x<=10000.0{Ok(x)}else{Err("Invalid primitive dimension".into())}};
    match g["type"].as_str(){
        Some("box")=>{
            let size=g["size"].as_array().filter(|s|s.len()==3).ok_or("Box requires size [x,y,z]")?;
            let(x,y,z)=(dimension(&size[0])?/2.0,dimension(&size[1])?/2.0,dimension(&size[2])?/2.0);
            let faces=[([1.,0.,0.],vec![[x,-y,-z],[x,y,-z],[x,y,z],[x,-y,z]]),([-1.,0.,0.],vec![[-x,y,-z],[-x,-y,-z],[-x,-y,z],[-x,y,z]]),([0.,1.,0.],vec![[-x,y,-z],[-x,y,z],[x,y,z],[x,y,-z]]),([0.,-1.,0.],vec![[x,-y,-z],[x,-y,z],[-x,-y,z],[-x,-y,-z]]),([0.,0.,1.],vec![[-x,-y,z],[x,-y,z],[x,y,z],[-x,y,z]]),([0.,0.,-1.],vec![[-x,y,-z],[x,y,-z],[x,-y,-z],[-x,-y,-z]])];
            for(i,(normal,positions))in faces.into_iter().enumerate(){let center=std::array::from_fn(|j|positions.iter().map(|p|p[j]).sum::<f64>()/4.0);d.faces.push(Face{id:format!("face-{i}"),kind:"plane".into(),center,origin:Some(center),direction:Some(normal),radius:None,normals:vec![normal;4],positions:positions.clone(),indices:vec![0,1,2,0,2,3],color:color.clone()});
                for j in 0..4{let a=positions[j];let b=positions[(j+1)%4];if a.as_slice()<b.as_slice(){d.feature_edges.extend([a,b]);d.edges.push(Edge{id:format!("edge-{}",d.edges.len()),kind:"line".into(),origin:Some(a),direction:Some(std::array::from_fn(|k|b[k]-a[k])),points:vec![a,b]});}}
            }
            for a in [-x,x]{for b in [-y,y]{for c in [-z,z]{d.vertices.push(Vertex{id:format!("vertex-{}",d.vertices.len()),point:[a,b,c]});}}}
        },
        Some("cylinder")=>{
            let r=dimension(&g["radius"])?;let half=dimension(&g["length"])?/2.0;
            let count=g["segments"].as_u64().unwrap_or(48);if !(3..=128).contains(&count){return Err("Cylinder segments must be 3..128".into());}let n=count as usize;
            let mut positions=vec![];let mut normals=vec![];let mut indices=vec![];
            for i in 0..n{let a=std::f64::consts::TAU*i as f64/n as f64;let b=std::f64::consts::TAU*(i+1)as f64/n as f64;let k=positions.len()as u32;
                positions.extend([[r*a.cos(),r*a.sin(),-half],[r*b.cos(),r*b.sin(),-half],[r*b.cos(),r*b.sin(),half],[r*a.cos(),r*a.sin(),half]]);
                if n<=12{let normal=[((a+b)/2.0).cos(),((a+b)/2.0).sin(),0.];normals.extend([normal;4]);}else{normals.extend([[a.cos(),a.sin(),0.],[b.cos(),b.sin(),0.],[b.cos(),b.sin(),0.],[a.cos(),a.sin(),0.]]);}
                indices.extend([k,k+1,k+2,k,k+2,k+3]);
            }
            d.faces.push(Face{id:"side".into(),kind:"cylinder".into(),center:[0.;3],origin:Some([0.;3]),direction:Some([0.,0.,1.]),radius:Some(r),positions,normals,indices,color:color.clone()});
            for (cap,z,normal)in [("bottom",-half,[0.,0.,-1.]),("top",half,[0.,0.,1.])]{let mut points=vec![];for i in 0..n{let a=std::f64::consts::TAU*i as f64/n as f64;points.push([r*a.cos(),r*a.sin(),z]);}
                let mut positions=vec![[0.,0.,z]];positions.extend(points.iter().copied());let mut indices=vec![];for i in 0..n{let a=i as u32+1;let b=((i+1)%n)as u32+1;if z>0.0{indices.extend([0,a,b]);}else{indices.extend([0,b,a]);}d.feature_edges.extend([points[i],points[(i+1)%n]]);}
                let count=positions.len();d.faces.push(Face{id:cap.into(),kind:"plane".into(),center:[0.,0.,z],origin:Some([0.,0.,z]),direction:Some(normal),radius:None,positions,normals:vec![normal;count],indices,color:color.clone()});
                points.push(points[0]);d.edges.push(Edge{id:format!("rim-{cap}"),kind:"circle".into(),origin:Some([0.,0.,z]),direction:Some([0.,0.,1.]),points});
            }
        },
        other=>return Err(format!("Unsupported browser primitive {other:?}; import its STEP geometry explicitly")),
    }Ok(d)
}
