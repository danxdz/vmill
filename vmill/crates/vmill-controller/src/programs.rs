//! Bounded Siemens-style source expansion. No Python eval or external execution.
use std::collections::BTreeMap;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Block { pub file:String, pub line:usize, pub text:String }

pub fn clean(line:&str)->Result<String,String> {
    let mut out=String::new(); let mut depth=0;
    for c in line.chars() {
        if c==';' && depth==0 {break;}
        match c { '('=>depth+=1, ')'=>{if depth==0{return Err("unmatched comment delimiter".into());}depth-=1;}, _ if depth==0=>out.push(c), _=>{} }
    }
    if depth!=0{return Err("unclosed comment".into());}
    Ok(out.trim().to_uppercase())
}

pub fn expression(text:&str, vars:&BTreeMap<String,f64>)->Result<f64,String> {
    struct Parser<'a>{s:&'a [u8],p:usize,v:&'a BTreeMap<String,f64>,depth:usize}
    impl Parser<'_>{
        fn space(&mut self){while self.p<self.s.len()&&self.s[self.p].is_ascii_whitespace(){self.p+=1;}}
        fn sum(&mut self)->Result<f64,String>{let mut a=self.product()?;loop{self.space();match self.s.get(self.p){Some(b'+')=>{self.p+=1;a+=self.product()?},Some(b'-')=>{self.p+=1;a-=self.product()?},_=>break}}Ok(a)}
        fn product(&mut self)->Result<f64,String>{let mut a=self.atom()?;loop{self.space();match self.s.get(self.p){Some(b'*')=>{self.p+=1;a*=self.atom()?},Some(b'/')=>{self.p+=1;let b=self.atom()?;if b==0.0{return Err("division by zero".into());}a/=b},_=>break}}Ok(a)}
        fn atom(&mut self)->Result<f64,String>{
            self.depth+=1;if self.depth>32{return Err("expression nesting limit".into());}self.space();
            let result=match self.s.get(self.p){
                Some(b'+')=>{self.p+=1;self.atom()?},Some(b'-')=>{self.p+=1;-self.atom()?},
                Some(b'(')|Some(b'[')=>{let end=if self.s[self.p]==b'(' {b')'}else{b']'};self.p+=1;let a=self.sum()?;self.space();if self.s.get(self.p)!=Some(&end){return Err("missing expression delimiter".into());}self.p+=1;a},
                Some(c) if c.is_ascii_alphabetic()||*c==b'_'||*c==b'$'=>{let start=self.p;while self.p<self.s.len()&&(self.s[self.p].is_ascii_alphanumeric()||b"_$[]".contains(&self.s[self.p])){self.p+=1;}let name=std::str::from_utf8(&self.s[start..self.p]).map_err(|e|e.to_string())?;*self.v.get(name).ok_or_else(||format!("undefined variable {name}"))?},
                Some(c) if c.is_ascii_digit()||*c==b'.'=>{let start=self.p;while self.p<self.s.len()&&(self.s[self.p].is_ascii_digit()||self.s[self.p]==b'.'){self.p+=1;}std::str::from_utf8(&self.s[start..self.p]).unwrap().parse::<f64>().map_err(|_|"invalid number")?},
                _=>return Err("expected number or variable".into())};
            self.depth-=1;Ok(result)
        }
    }
    if text.len()>4096{return Err("expression length limit".into());}
    let mut p=Parser{s:text.as_bytes(),p:0,v:vars,depth:0};let value=p.sum()?;p.space();
    if p.p!=p.s.len()||!value.is_finite(){return Err(format!("invalid expression {text}"));}Ok(value)
}
fn condition(s:&str,v:&BTreeMap<String,f64>)->Result<bool,String>{
    for op in ["<=",">=","<>","==","<",">"] {if let Some((a,b))=s.split_once(op){let a=expression(a,v)?;let b=expression(b,v)?;return Ok(match op{"<="=>a<=b,">="=>a>=b,"<>"=>a!=b,"=="=>a==b,"<"=>a<b,_=>a>b});}}
    Err("condition requires a comparison".into())
}
fn variable(s:&str)->bool{!s.is_empty()&&s.bytes().all(|c|c.is_ascii_alphanumeric()||b"_$[]".contains(&c))&&(s.starts_with('R')||s.starts_with("BP_")||s.starts_with('$')||s.starts_with('_'))}
fn file_key(s:&str)->String{s.trim().trim_matches('"').replace('\\',"/").rsplit('/').next().unwrap_or(s).to_uppercase()}

pub fn expand(source:&str, files:&BTreeMap<String,String>, macros:&BTreeMap<String,String>)->Result<Vec<Block>,String>{
    struct Compiler<'a>{files:BTreeMap<String,&'a str>,macros:&'a BTreeMap<String,String>,vars:BTreeMap<String,f64>,out:Vec<Block>,steps:usize}
    impl Compiler<'_>{
        fn run(&mut self,name:&str,source:&str,depth:usize)->Result<(),String>{
            if depth>16{return Err("subprogram recursion limit".into());}
            let lines:Vec<_>=source.lines().collect();let mut labels=BTreeMap::new();
            for(i,line)in lines.iter().enumerate(){let line=line.split(';').next().unwrap_or("");if let Some((label,_))=line.split_once(':'){let label=label.trim().to_uppercase();if label.is_empty()||!label.bytes().all(|c|c.is_ascii_alphanumeric()||c==b'_'){return Err(format!("{name}: invalid label"));}if labels.insert(label,i).is_some(){return Err(format!("{name}: duplicate label"));}}}
            let mut pc=0;
            while pc<lines.len(){
                self.steps+=1;if self.steps>50_000||self.out.len()>20_000{return Err("program expansion limit (loop or oversized program)".into());}
                let raw=lines[pc].split(';').next().unwrap_or("").trim();let line_number=pc+1;pc+=1;
                let raw=if let Some((_,tail))=raw.split_once(':'){tail.trim()}else{raw};
                // Calls and expressions keep parentheses; semicolon is the Siemens comment form here.
                let raw=raw.split(';').next().unwrap_or("").trim().to_uppercase();
                if raw.is_empty()||raw=="%"{continue;}
                let text=if raw.starts_with('N'){let n=raw.bytes().skip(1).take_while(|c|c.is_ascii_digit()).count();if n>0 {raw[1+n..].trim()}else{&raw}}else{&raw};
                if text.starts_with("DEF REAL ") {for item in text[9..].split(','){let item=item.trim();let (key,val)=item.split_once('=').unwrap_or((item,"0"));if !variable(key.trim()){return Err("unsupported variable declaration".into());}self.vars.insert(key.trim().into(),expression(val,&self.vars)?);}continue;}
                if let Some((key,val))=text.split_once('='){if variable(key.trim())&&!val.starts_with('='){let value=expression(val,&self.vars)?;self.vars.insert(key.trim().into(),value);continue;}}
                let jump=if let Some(rest)=text.strip_prefix("IF "){let (cond,dest)=rest.split_once(" GOTOF ").or_else(||rest.split_once(" GOTOB ")).ok_or("only IF comparison GOTOF/GOTOB is supported")?;if condition(cond,&self.vars)?{Some(dest)}else{continue;}}else{text.strip_prefix("GOTOF ").or_else(||text.strip_prefix("GOTOB ")).or_else(||text.strip_prefix("GOTO "))};
                if let Some(label)=jump {let to=*labels.get(label.trim()).ok_or_else(||format!("unknown label {label}"))?;if text.contains("GOTOF ")&&to<pc-1{return Err("GOTOF target is behind current block".into());}if text.contains("GOTOB ")&&to>pc-1{return Err("GOTOB target is ahead of current block".into());}pc=to;continue;}
                if text=="M17"||text=="RET"{if depth==0{return Err("return outside subprogram".into());}return Ok(());}
                if text=="M30"||text=="M2"{self.out.push(Block{file:name.into(),line:line_number,text:"@END".into()});return Ok(());}
                if text.starts_with("WAITM(")&&text.ends_with(')'){self.out.push(Block{file:name.into(),line:line_number,text:format!("@{text}")});continue;}
                if text=="M0"||text=="M1"{self.out.push(Block{file:name.into(),line:line_number,text:format!("@{text}")});continue;}
                let mapped=self.macros.get(text).cloned();
                let (call,args)=if let Some((call,args))=text.split_once('('){if text.ends_with(')'){(call,Some(&args[..args.len()-1]))}else{(text,None)}}else{(text,None)};
                let requested=mapped.as_deref().unwrap_or(call);
                let candidate=file_key(requested);
                let key=[candidate.clone(),format!("{candidate}.SPF"),format!("{candidate}.NC"),format!("N_{candidate}_SPF.TXT")].into_iter().find(|k|self.files.contains_key(k));
                if let Some(key)=key {
                    let mut saved=Vec::new();
                    if let Some(args)=args {for(i,arg)in args.split(',').enumerate(){let value=if arg.trim().is_empty(){0.0}else{expression(arg,&self.vars)?};for(k,v)in [(format!("BP_{}",i+1),value),(format!("$P_SUBPAR[{}]",i+1),if arg.trim().is_empty(){0.0}else{1.0})]{let old=self.vars.insert(k.clone(),v);saved.push((k,old));}}}
                    let sub=self.files[&key];self.run(&key,sub,depth+1)?;
                    for(k,old)in saved{if let Some(v)=old{self.vars.insert(k,v);}else{self.vars.remove(&k);}}
                    continue;
                }else if mapped.is_some(){return Err(format!("macro {text}: missing program {requested}"));}
                let mut substituted=String::new();let bytes=text.as_bytes();let mut i=0;
                while i<bytes.len(){
                    if bytes[i]==b'=' {i+=1;let start=i;if bytes.get(i)==Some(&b'(')||bytes.get(i)==Some(&b'['){let open=bytes[i];let close=if open==b'(' {b')'}else{b']'};let mut level=0;while i<bytes.len(){if bytes[i]==open{level+=1;}if bytes[i]==close{level-=1;if level==0{i+=1;break;}}i+=1;}}else{while i<bytes.len()&&!bytes[i].is_ascii_whitespace(){i+=1;}}substituted.push_str(&format!("{}",expression(&text[start..i],&self.vars)?));}
                    else{substituted.push(bytes[i]as char);i+=1;}
                }
                let text=clean(&substituted)?;
                if !text.is_empty(){self.out.push(Block{file:name.into(),line:line_number,text});}
            }Ok(())
        }
    }
    let mut normalized=BTreeMap::new();for(k,v)in files {let k=file_key(k);if normalized.insert(k,v.as_str()).is_some(){return Err("duplicate backup program name".into());}}
    let mut c=Compiler{files:normalized,macros,vars:BTreeMap::new(),out:Vec::new(),steps:0};c.run("MAIN",source,0)?;Ok(c.out)
}

#[cfg(test)]mod tests{
    use super::*;
    #[test]fn expressions_are_bounded_and_do_not_execute_code(){let v=BTreeMap::from([("R1".into(),3.0)]);assert_eq!(expression("2*(R1+1)",&v).unwrap(),8.0);assert!(expression("__import__('os')",&v).is_err());assert!(expression("1/0",&v).is_err());}
    #[test]fn loop_executes_variables_at_runtime_order(){let b=expand("R1=0\nLOOP: R1=R1+1\nG1 X=R1\nIF R1<3 GOTOB LOOP\nM30",&BTreeMap::new(),&BTreeMap::new()).unwrap();assert_eq!(b.iter().map(|b|b.text.as_str()).collect::<Vec<_>>(),vec!["G1 X1","G1 X2","G1 X3","@END"]);}
    #[test]fn return_is_not_optional_stop_and_omitted_arguments_are_distinct(){let files=BTreeMap::from([("BP1.SPF".into(),"G1 X=BP_1 Y=$P_SUBPAR[2]\nM17".into())]);let b=expand("BP1(5,)\nG1 Z2",&files,&BTreeMap::new()).unwrap();assert_eq!(b[0].text,"G1 X5 Y0");assert_eq!(b[1].text,"G1 Z2");}
    #[test]fn infinite_loop_is_reported(){assert!(expand("LOOP: GOTOB LOOP",&BTreeMap::new(),&BTreeMap::new()).is_err());}
}
