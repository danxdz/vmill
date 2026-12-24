//! Strict, simulation-only FANUC-style G0/G1 subset. Not an executable machine postprocessor.
use vmill_machine::Machine;
#[derive(Clone,Copy,Debug,PartialEq,Eq)]pub enum Motion { Rapid, Feed }
#[derive(Clone,Debug)]pub struct Segment {pub line:usize,pub mode:Motion,pub from_x:f64,pub from_z:f64,pub to_x:f64,pub to_z:f64,pub feed:f64}
#[derive(Clone,Debug)]pub struct Program {pub segments:Vec<Segment>,pub stopped:bool}

pub fn parse(source:&str,machine:&Machine)->Result<Program,String>{
 let x=machine.axes.get("X").ok_or("X axis missing")?;let z=machine.axes.get("Z").ok_or("Z axis missing")?;
 let (mut x_pos,mut z_pos)=(x.home,z.home);
 let mut absolute=true;let mut unit=1.;let mut mode=Motion::Rapid;let mut feed=200.;
 let mut segments=Vec::new();let mut stopped=false;
 for (line0,raw) in source.lines().enumerate(){
   let line=line0+1;
   let mut filtered=String::new();let mut comment=false;
   for c in raw.chars(){if c=='(' {comment=true;continue;} if c==')'{comment=false;continue;}if comment||c==';'{if c==';'{break;}continue;}filtered.push(c.to_ascii_uppercase());}
   let trim=filtered.trim();if trim.is_empty()||trim=="%"||trim.starts_with('O')&&trim[1..].chars().all(|c|c.is_ascii_digit()){continue;}
   let bytes=filtered.as_bytes();let mut i=0;let mut words=Vec::<(char,f64)>::new();
   while i<bytes.len(){if bytes[i].is_ascii_whitespace(){i+=1;continue;}
     if !bytes[i].is_ascii_alphabetic(){return Err(format!("line {line}: unsupported syntax"));}
     let key=bytes[i] as char;i+=1;while i<bytes.len()&&bytes[i].is_ascii_whitespace(){i+=1;}
     let start=i; if i<bytes.len()&&(bytes[i]==b'-'||bytes[i]==b'+'){i+=1;}
     while i<bytes.len()&&(bytes[i].is_ascii_digit()||bytes[i]==b'.'){i+=1;}
     if i==start{return Err(format!("line {line}: missing numeric word"));}
     let num=filtered[start..i].parse::<f64>().map_err(|_|format!("line {line}: bad number"))?;
     if !num.is_finite(){return Err(format!("line {line}: nonfinite value"));}words.push((key,num));
   }
   // Modal words apply before axis values regardless of block word ordering.
   for (key,n) in &words {if *key=='G'{let g=*n as i32; if *n!=g as f64{return Err(format!("line {line}: non-integer G code"));}
      match g{0=>mode=Motion::Rapid,1=>mode=Motion::Feed,90=>absolute=true,91=>absolute=false,20=>unit=25.4,21=>unit=1.,_=>return Err(format!("line {line}: unsupported G{g}"))}
   }}
   let(mut nx,mut nz)=(x_pos,z_pos);let mut stop=false;
   for (key,n) in words{match key{
      'G'|'N'=>(),
      'X'=>nx=if absolute{n*unit}else{x_pos+n*unit},
      'Z'=>nz=if absolute{n*unit}else{z_pos+n*unit},
      'F'=>if n<=0.{return Err(format!("line {line}: invalid feed"));}else{feed=n*unit},
      'M'=>if n == 2.0 || n == 30.0 {stop=true}else{return Err(format!("line {line}: unsupported M{n}"))},
      _=>return Err(format!("line {line}: unsupported {key} word")),
   }}
   if nx!=x_pos||nz!=z_pos{
     if nx<x.min||nx>x.max{return Err(format!("line {line}: X travel exceeded"));}
     if nz<z.min||nz>z.max{return Err(format!("line {line}: Z travel exceeded"));}
     segments.push(Segment{line,mode,from_x:x_pos,from_z:z_pos,to_x:nx,to_z:nz,feed});x_pos=nx;z_pos=nz;
   }
   if stop{stopped=true;break;}
 }
 Ok(Program{segments,stopped})
}
#[cfg(test)]mod tests {
 use super::*;
 use vmill_machine_lathe::create;
 #[test]fn parses_basic_moves(){let p=parse("G21 G90\nG0 X60 Z80\nG1 X40 Z20 F200\nM30",&create()).unwrap();assert_eq!(p.segments.len(),2);assert!(p.stopped);assert_eq!(p.segments[1].to_x,40.);}
 #[test]fn incremental_mode_is_modal(){let p=parse("G91\nG1 X10\nG1 Z-10\nM30",&create()).unwrap();assert_eq!(p.segments[1].to_x,10.);assert_eq!(p.segments[1].to_z,-10.);}
 #[test]fn unsupported_g2_fails_closed(){assert!(parse("G2 X20 Z0",&create()).is_err());}
 #[test]fn out_of_travel_fails_closed(){assert!(parse("G0 X1000",&create()).is_err());}
 #[test]fn tool_call_fails_closed(){assert!(parse("T0101 G0 X20",&create()).is_err());}
}
