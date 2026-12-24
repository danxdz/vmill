//! Offline controller runner, also useful for reproducing imported program issues.
fn main()->Result<(),Box<dyn std::error::Error>>{
    let path=std::env::args().nth(1).ok_or("usage: preview controller.vmill-nc.json")?;
    let source=std::fs::read_to_string(path)?;
    let request:vmill_controller::Request=serde_json::from_str(&source)?;
    let report=vmill_controller::simulate(&request).map_err(std::io::Error::other)?;
    println!("{}",serde_json::to_string(&report)?);Ok(())
}
