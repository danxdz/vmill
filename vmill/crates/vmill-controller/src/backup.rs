//! Text program inventory and Siemens JOB selection recovered from the Python prototypes.
use std::collections::BTreeMap;
use serde::{Deserialize,Serialize};
#[derive(Serialize,Deserialize)]pub struct Selection {pub channel:u32,pub name:String,pub source:String}
pub fn select_job(job:&str,files:&BTreeMap<String,String>)->Result<Vec<Selection>,String>{
    let mut selected=BTreeMap::new();
    for (index,line)in job.lines().enumerate(){
        let line=line.split(';').next().unwrap_or("").trim();let upper=line.to_uppercase();let words:Vec<_>=upper.split_whitespace().collect();
        if words.first()!=Some(&"SELECT"){continue;}
        let name=words.get(1).ok_or_else(||format!("JOB line {}: missing program",index+1))?.trim_matches('"');
        let channel=words.iter().find_map(|s|s.strip_prefix("CH=")).ok_or("JOB SELECT has no CH=")?.parse::<u32>().map_err(|_|"invalid JOB channel")?;
        let hits:Vec<_>=files.iter().filter(|(k,_)|k.replace('\\',"/").rsplit('/').next().unwrap_or(k).eq_ignore_ascii_case(name)).collect();
        if hits.len()!=1{return Err(format!("JOB {name}: expected one program, found {}",hits.len()));}
        if selected.insert(channel,Selection{channel,name:name.into(),source:hits[0].1.clone()}).is_some(){return Err(format!("JOB has multiple selections for channel {channel}; sequence needs an adapter"));}
    }
    if selected.is_empty(){return Err("no SELECT program CH= entries in JOB".into());}Ok(selected.into_values().collect())
}
#[cfg(test)]mod tests{use super::*;#[test]fn job_loads_both_channels_without_executing_programs(){let files=BTreeMap::from([("backup/A.MPF".into(),"M30".into()),("B.MPF".into(),"M2".into())]);let s=select_job("SELECT A.MPF CH=1\nSELECT B.MPF CH=2",&files).unwrap();assert_eq!(s.len(),2);assert_eq!(s[1].source,"M2");}}
