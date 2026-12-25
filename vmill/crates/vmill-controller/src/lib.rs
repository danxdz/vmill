//! Recovered VMill controller preview, isolated from CAD and machine transforms.
pub mod engine;
pub mod programs;
pub mod backup;
use engine::{AxisType, ChannelAxisMap, MachineBrain, MachineState};
use programs::Block;
use serde::{Deserialize,Serialize};
use std::collections::{BTreeMap,BTreeSet};

#[derive(Clone,Serialize,Deserialize)]
pub struct AxisSpec { pub name:String, #[serde(default)] pub target:String, pub min:f64,pub max:f64,#[serde(default)]pub position:f64,#[serde(default)]pub rotary:bool,#[serde(default="one")]pub physical_per_program:f64 }
fn one()->f64{1.0}
#[derive(Clone,Serialize,Deserialize)]
pub struct ToolSpec {pub slot:i32,pub radius:f64,pub length:f64,#[serde(default)]pub cut_length:f64,#[serde(default)]pub tip:String}
#[derive(Clone,Serialize,Deserialize)]
pub struct ChannelSpec {pub id:u32,pub source:String,pub axes:Vec<AxisSpec>,#[serde(default)]pub tools:Vec<ToolSpec>,#[serde(default)]pub offsets:BTreeMap<String,BTreeMap<String,f64>>,#[serde(default="direct_change")]pub tool_change:String}
fn direct_change()->String{"direct".into()}
#[derive(Clone,Serialize,Deserialize)]
pub struct Request {#[serde(default)]pub continue_stops:bool,pub channels:Vec<ChannelSpec>,#[serde(default)]pub files:BTreeMap<String,String>,#[serde(default)]pub macros:BTreeMap<String,String>,#[serde(default="default_duration")]pub max_seconds:f64}
fn default_duration()->f64{120.0}
#[derive(Serialize)]pub struct Event {pub channel:u32,pub file:String,pub line:usize,pub text:String,pub time:f64}
#[derive(Clone,Serialize)]pub struct Frame {pub time:f64,pub positions:BTreeMap<String,f64>,pub channels:Vec<FrameChannel>}
#[derive(Clone,Serialize)]pub struct FrameChannel {pub wcs:String,pub id:u32,pub file:String,pub line:usize,pub tool:i32,pub spindle:f64,pub coolant:bool,pub motion:i32,pub feed:f64}
#[derive(Serialize)]pub struct CutSample {pub time:f64,pub tip:[f64;3],pub tool:i32,pub motion:i32,pub radius:f64,pub cut_length:f64}
#[derive(Clone,Serialize)]pub struct CutPrimitive {pub start_time:f64,pub end_time:f64,pub start:[f64;3],pub end:[f64;3],pub tool:i32,pub radius:f64,pub cut_length:f64,pub arc:Option<engine::TraceArc>}
#[derive(Serialize)]pub struct Report {pub cut_primitives:Option<Vec<CutPrimitive>>,pub frames:Vec<Frame>,pub cut_samples:Vec<CutSample>,pub events:Vec<Event>,pub final_states:Vec<MachineState>,pub warnings:Vec<String>,pub complete:bool,pub duration:f64,pub stop_reason:Option<String>}

/// Strict words accepted by the recovered subset. Unknown codes never disappear silently.
pub fn words(text:&str)->Result<Vec<(char,f64)>,String>{
    let b=text.as_bytes();let mut i=0;let mut result=Vec::new();
    while i<b.len(){if b[i].is_ascii_whitespace(){i+=1;continue;}let code=b[i]as char;if !code.is_ascii_uppercase(){return Err(format!("unexpected character {}",b[i]as char));}i+=1;while i<b.len()&&b[i].is_ascii_whitespace(){i+=1;}
        let start=i;if matches!(b.get(i),Some(b'+')|Some(b'-')){i+=1;}while i<b.len()&&(b[i].is_ascii_digit()||b[i]==b'.'){i+=1;}
        let value=text[start..i].parse::<f64>().map_err(|_|format!("missing or invalid numeric value for {code}"))?;
        if !value.is_finite(){return Err("non-finite NC word".into());}result.push((code,value));
    }Ok(result)
}
fn normalize(blocks:Vec<Block>,axes:&[AxisSpec],tools:&[ToolSpec])->Result<Vec<Block>,String>{
    let mut out=Vec::new();let mut inch=false;
    for block in blocks{
        let error=|s:String|format!("{}:{}: {s}",block.file,block.line);
        if block.text.starts_with('@'){out.push(block);continue;}
        let words=words(&block.text).map_err(error)?;let mut modal=Vec::new();let mut motion=String::new();let mut events=Vec::new();let mut selected=None;let mut change_tool=false;
        for(c,v)in words{
            if matches!(c,'G'|'M'|'T'|'D'|'H')&&v.fract()!=0.0{return Err(error(format!("fractional {c} codes are unsupported")));}
            match c{
                'N'=>continue,
                'G'=>{
                    let g=v as i32;
                    if ![0,1,2,3,17,20,21,40,41,42,43,49,54,55,56,57,58,59,61,64,90,91,94].contains(&g){return Err(error(format!("G{g} is not implemented; G18/G19 and canned cycles need a controller adapter")));}
                    if g==94{continue;}if g==20{inch=true;}if g==21{inch=false;}
                    if matches!(g,20|21|54..=59|90|91){modal.push(format!("G{g}"));continue;}
                    if (g==41||g==42)&&!axes.iter().any(|a|a.name=="Y"){return Err(error("G41/G42 currently requires mapped X and Y".into()));}
                },
                'M'=>{
                    if [0,1,2,30].contains(&(v as i32)){events.push(if v==2.0||v==30.0{"END".into()}else{format!("M{v}")});continue;}
                    if ![3,4,5,6,8,9].contains(&(v as i32)){return Err(error(format!("M{v} requires an explicit macro or controller adapter")));}
                    if v==6.0{change_tool=true;continue;}events.push(format!("M{v}"));
                },
                'X'|'Y'|'Z'|'A'|'B'|'C'=>{let a=axes.iter().find(|a|a.name==c.to_string()).ok_or_else(||error(format!("axis {c} is not mapped")))?;if inch&&a.rotary{return Err(error("inch mode with rotary motion is not supported".into()));}},
                'T'=>{if v<0.0||(v>0.0&&!tools.iter().any(|t|t.slot==v as i32)){return Err(error(format!("tool T{v} is missing from this channel's tool table")));}selected=Some(v as i32);continue;},
                'F'=>if v<=0.0{return Err(error("feed must be positive".into()));},
                'S'|'D'|'H'=>{if v<0.0{return Err(error(format!("negative {c} register")));}if matches!(c,'D'|'H')&&v>0.0&&!tools.iter().any(|t|t.slot==v as i32){return Err(error(format!("missing {c}{v} tool table register")));}},
                'I'|'J'|'R'=>{},
                _=>return Err(error(format!("word {c} is not implemented"))),
            }
            motion.push_str(&format!("{c}{v} "));
        }
        for text in modal {out.push(Block{file:block.file.clone(),line:block.line,text});}
        if let Some(slot)=selected{out.push(Block{file:block.file.clone(),line:block.line,text:format!("@SELECT {slot}")});}
        if change_tool{out.push(Block{file:block.file.clone(),line:block.line,text:"@LOAD".into()});}
        // Selection/load precede any motion on the same NC line.
        if !motion.trim().is_empty(){out.push(Block{file:block.file.clone(),line:block.line,text:motion.trim().into()});}
        for text in events{out.push(Block{file:block.file.clone(),line:block.line,text:if text=="END"||text=="M0"||text=="M1"{format!("@{text}")}else{format!("@EVENT {text}")}});}
    }Ok(out)
}
struct Runner {spec:ChannelSpec,brain:MachineBrain,blocks:Vec<Block>,handled:i32,waiting:Option<(u32,BTreeSet<u32>)>,ended:bool,selected:i32}
fn barrier(text:&str)->Result<(u32,BTreeSet<u32>),String>{let body=text.strip_prefix("@WAITM(").and_then(|s|s.strip_suffix(')')).ok_or("invalid WAITM")?;let values:Vec<u32>=body.split(',').map(|s|s.trim().parse::<u32>().map_err(|_|"WAITM requires numeric marker and channel IDs".to_string())).collect::<Result<_,_>>()?;if values.len()<3{return Err("WAITM requires a marker and at least two channels".into());}let ids:BTreeSet<_>=values[1..].iter().copied().collect();if ids.len()!=values.len()-1{return Err("duplicate WAITM channel".into());}Ok((values[0],ids))}

pub fn simulate(request:&Request)->Result<Report,String>{
    if request.channels.is_empty()||request.channels.len()>8{return Err("configure 1 to 8 channels".into());}
    if !request.max_seconds.is_finite()||request.max_seconds<=0.0||request.max_seconds>1800.0{return Err("duration must be 0..1800 seconds".into());}
    if request.files.len()>1000||request.files.values().map(|s|s.len()).sum::<usize>()>10_000_000{return Err("backup program size limit".into());}
    let ids:BTreeSet<_>=request.channels.iter().map(|c|c.id).collect();if ids.len()!=request.channels.len(){return Err("duplicate channel ID".into());}
    let mut targets=BTreeSet::new();let mut runners=Vec::new();
    for spec in &request.channels {
        if spec.source.len()>1_000_000||spec.axes.is_empty()||spec.axes.len()>6{return Err("channel source/axis count limit".into());}
        let mut labels=BTreeSet::new();let mut brain=MachineBrain::new();let mut map=Vec::new();
        for a in &spec.axes {
            if a.name.len()!=1||!"XYZABC".contains(&a.name)||!labels.insert(a.name.clone()){return Err("axis labels must be unique X/Y/Z/A/B/C within each channel".into());}
            if !a.target.is_empty()&&!targets.insert(a.target.clone()){return Err(format!("shared axis {} requires a resource scheduler",a.target));}
            if !a.physical_per_program.is_finite()||a.physical_per_program<=0.0||a.physical_per_program>100.0{return Err("invalid axis program scale".into());}
            if ![a.min,a.max,a.position].iter().all(|v|v.is_finite())||a.min>=a.max||a.position<a.min||a.position>a.max{return Err(format!("invalid axis limits/position for {}",a.name));}
            let id=brain.add_axis(a.name.clone(),if a.rotary {AxisType::Rotary}else{AxisType::Linear},a.min,a.max);brain.set_program_scale(id,a.physical_per_program);brain.seed_position(id,a.position);map.push(ChannelAxisMap{axis_id:id,display_label:a.name.clone()});
        }
        brain.add_channel(spec.id,map);
        let mut slots=BTreeSet::new();for t in &spec.tools{if t.slot<0||!slots.insert(t.slot)||!t.radius.is_finite()||!t.length.is_finite()||!t.cut_length.is_finite()||t.radius<0.0||t.length<0.0||t.cut_length<0.0{return Err("invalid or duplicate tool table entry".into());}brain.set_tool_table_entry(0,t.slot,t.length,t.radius);}
        for(label,offsets)in &spec.offsets{
            let wcs=["G54","G55","G56","G57","G58","G59"].iter().position(|v|*v==label).ok_or("unsupported work offset")?;
            for(name,value)in offsets{let index=spec.axes.iter().position(|a|&a.name==name).ok_or("offset axis not mapped")?;if !value.is_finite(){return Err("non-finite work offset".into());}brain.set_work_zero(index as u32,wcs,*value);}
        }
        if !["direct","m6"].contains(&spec.tool_change.as_str()){return Err("tool_change must be direct or m6".into());}
        let blocks=normalize(programs::expand(&spec.source,&request.files,&request.macros)?,&spec.axes,&spec.tools)?;
        for b in &blocks{if b.text.starts_with("@WAITM"){let(_,members)=barrier(&b.text)?;if !members.contains(&spec.id)||!members.is_subset(&ids){return Err(format!("channel {}: WAITM references invalid participants",spec.id));}}}
        brain.load_program(0,blocks.iter().map(|b|b.text.as_str()).collect::<Vec<_>>().join("\n"));
        runners.push(Runner{spec:spec.clone(),brain,blocks,handled:-1,waiting:None,ended:false,selected:0});
    }
    let trace_eligible=request.channels.len()==1&&request.channels[0].axes.len()==3&&request.channels[0].axes.iter().all(|a|!a.rotary&&(a.physical_per_program-1.).abs()<1e-12)&&["X","Y","Z"].iter().all(|n|request.channels[0].axes.iter().any(|a|a.name==*n));
    if trace_eligible { runners[0].brain.enable_stock_trace(); }
    let mut cut_primitives=Vec::new();
    let mut frames=Vec::new();let mut cut_samples=Vec::new();let mut events=Vec::new();let mut time=0.0;let dt=0.02;let mut duration=0.0;let mut complete=false;let mut stop_reason=None;
    while time<=request.max_seconds {
        let mut positions=BTreeMap::new();let mut channels=Vec::new();
        for r in &mut runners{
            if let Some(error)=r.brain.fault.take(){return Err(format!("channel {}: {error}",r.spec.id));}
            let state=r.brain.get_full_state();let ch=&state.channels[0];
            if ch.paused&&ch.active_pc!=r.handled{
                r.handled=ch.active_pc;if let Some(b)=r.blocks.get(ch.active_pc.max(0)as usize){
                    events.push(Event{channel:r.spec.id,file:b.file.clone(),line:b.line,text:b.text.trim_start_matches('@').into(),time});
                    if b.text.starts_with("@WAITM"){r.waiting=Some(barrier(&b.text)?);}
                    else if b.text=="@END"{r.ended=true;r.brain.finish();}
                    else if b.text=="@M0"||b.text=="@M1"{if request.continue_stops{r.brain.resume();}else{stop_reason=Some(format!("CH{} {}:{}: {} program stop",r.spec.id,b.file,b.line,b.text.trim_start_matches('@')));}}
                    else if let Some(slot)=b.text.strip_prefix("@SELECT "){
                        r.selected=slot.parse().map_err(|_|"invalid selected tool")?;
                        if r.spec.tool_change=="direct"{r.brain.set_active_tool(0,r.selected);}r.brain.resume();
                    }
                    else if b.text=="@LOAD"{r.brain.set_active_tool(0,r.selected);r.brain.resume();}
                    else{r.brain.resume();}
                }
            }
            let state=r.brain.get_full_state();let ch=&state.channels[0];
            for(id,target)in r.brain.pending_targets(){let a=&r.spec.axes[id as usize];if !target.is_finite()||target<a.min-1e-8||target>a.max+1e-8{return Err(format!("channel {} {}: target {target} exceeds [{}, {}]",r.spec.id,a.name,a.min,a.max));}}
            for (i,a)in state.axes.iter().enumerate(){let target=&r.spec.axes[i].target;let key=if target.is_empty(){format!("CH{}:{}",r.spec.id,a.physical_name)}else{target.clone()};positions.insert(key,a.position);}
            // Stock prototype is explicitly restricted to one translating XYZ channel.
            if request.channels.len()==1&&r.spec.axes.len()==3&&r.spec.axes.iter().all(|a|!a.rotary)&&["X","Y","Z"].iter().all(|name|r.spec.axes.iter().any(|a|a.name==*name)){
                if let Some(tool)=r.spec.tools.iter().find(|t|t.slot==ch.active_tool&&t.radius>0.0&&t.cut_length>0.0){let position=|name:&str|state.axes.iter().find(|a|a.physical_name==name).unwrap().position;cut_samples.push(CutSample{time,tip:[position("X"),position("Y"),position("Z")-tool.length],tool:tool.slot,motion:if ch.spindle_mode==5||ch.spindle_rpm<=0.0{0}else{ch.current_motion},radius:tool.radius,cut_length:tool.cut_length});}
            }
            let b=r.blocks.get(ch.active_pc.max(0)as usize);channels.push(FrameChannel{wcs:format!("G{}",54+state.active_wcs),id:r.spec.id,file:b.map(|b|b.file.clone()).unwrap_or_default(),line:if ch.active_pc<0{0}else{b.map(|b|b.line).unwrap_or(0)},tool:ch.active_tool,spindle:ch.spindle_rpm,coolant:ch.coolant_on,motion:ch.current_motion,feed:ch.feed_rate});
        }
        let release:Vec<_>=runners.iter().filter_map(|r|r.waiting.as_ref()).filter(|wait|wait.1.iter().all(|id|runners.iter().any(|r|r.spec.id==*id&&r.waiting.as_ref()==Some(*wait)))).cloned().collect();
        for r in &mut runners{if r.waiting.as_ref().is_some_and(|w|release.contains(w)){r.waiting=None;r.brain.resume();}}
        complete=runners.iter().all(|r|r.ended||!r.brain.get_full_state().channels[0].is_running);
        frames.push(Frame{time,positions,channels});
        duration=time;if complete||stop_reason.is_some(){break;}
        if runners.iter().all(|r|r.ended||r.waiting.is_some()||!r.brain.get_full_state().channels[0].is_running){return Err("WAITM deadlock: channels are waiting for incompatible or finished participants".into());}
        for r in &mut runners{if !r.ended&&r.waiting.is_none(){r.brain.tick(dt*1000.0);}}
        if trace_eligible {
            let runner=&mut runners[0];
            for trace in runner.brain.take_stock_trace() {
                if let Some(tool)=runner.spec.tools.iter().find(|t|t.slot==trace.tool&&t.radius>0.&&t.cut_length>0.) {
                    let mut start=trace.start;let mut end=trace.end;
                    start[2]-=tool.length;end[2]-=tool.length;
                    cut_primitives.push(CutPrimitive {start_time:trace.start_time,end_time:trace.end_time,start,end,tool:trace.tool,radius:tool.radius,cut_length:tool.cut_length,arc:trace.arc});
                }
            }
        }
        time+=dt;
    }
    Ok(Report{cut_primitives:if trace_eligible&&complete&&runners[0].brain.trace_valid {Some(cut_primitives)}else{None},frames,cut_samples,events,final_states:runners.iter().map(|r|r.brain.get_full_state()).collect(),warnings:vec!["Recovered controller subset: G17 arcs and XY compensation; no complete 840D/PLC emulation.".into(),"Preview motion timing uses coordinated interpolation; controller acceleration and machining cycle time are not validated.".into()],complete,duration,stop_reason})
}

#[cfg(test)]mod tests{
    use super::*;
    fn request(code:&str)->Request{Request{continue_stops:false,channels:vec![ChannelSpec{id:1,source:code.into(),axes:["X","Y","Z"].iter().map(|s|AxisSpec{name:(*s).into(),target:(*s).into(),min:-100.0,max:100.0,position:0.0,rotary:false,physical_per_program:1.0}).collect(),tools:vec![],offsets:BTreeMap::new(),tool_change:"direct".into()}],files:BTreeMap::new(),macros:BTreeMap::new(),max_seconds:30.0}}
    #[test]fn stock_trace_preserves_helix_work_offsets_and_tool_tip() {
        let mut r=tool_request("T1\nS3000 M3\nG54 G17 G90\nG1 X10 Y0 Z31 F600\nG3 X10 Y0 Z27 I-10 J0 F1200\nM5\nG1 X20 F600\nM30","direct");
        r.channels[0].offsets.insert("G54".into(),BTreeMap::from([("X".into(),5.),("Y".into(),7.),("Z".into(),10.)]));
        let report=simulate(&r).unwrap();assert!(report.complete);
        let path=report.cut_primitives.unwrap();assert_eq!(path.len(),2,"{}",path.len());
        let arc=&path[1];assert_eq!(arc.tool,1);assert_eq!(arc.radius,2.);assert_eq!(arc.cut_length,10.);
        let geometry=arc.arc.as_ref().unwrap();assert_eq!(geometry.center,[5.,7.]);assert!((geometry.sweep-std::f64::consts::TAU).abs()<1e-10);
        assert!((arc.start[2]-11.).abs()<1e-8);assert!((arc.end[2]-7.).abs()<1e-8);
        assert!(arc.start_time>=path[0].end_time);assert!(arc.end_time>arc.start_time);
        // F1200 = 20 mm/s: actual timing uses the controller's refined chords.
        let seconds=((std::f64::consts::TAU*10.).powi(2)+16.).sqrt()/20.;
        assert!((arc.end_time-arc.start_time-seconds).abs()<0.01);
    }
    #[test]fn stock_trace_is_feed_independent_and_compensation_falls_back() {
        let run=|feed:f64|{let mut r=tool_request(&format!("T1\nS3000 M3\nG1 X5 F{feed}\nG2 X5 Y0 Z-4 I-5 J0\nM30"),"direct");r.max_seconds=120.;simulate(&r).unwrap().cut_primitives.unwrap()};
        let fast=run(6000.);let slow=run(60.);
        assert_eq!(fast.len(),slow.len());
        for (a,b) in fast.iter().zip(&slow) {assert_eq!(a.start,b.start);assert_eq!(a.end,b.end);assert_eq!(a.arc.as_ref().map(|g|g.sweep),b.arc.as_ref().map(|g|g.sweep));}
        let report=simulate(&tool_request("T1\nS3000 M3\nG41 X10 F600\nG1 Y10\nM30","direct")).unwrap();assert!(report.cut_primitives.is_none());
    }
    #[test]fn recovered_arc_and_units_run_natively(){let r=simulate(&request("G21 G90\nG1 X10 F600\nG3 X0 Y10 I-10 J0\nM30")).unwrap();assert!(r.complete);assert!((r.final_states[0].axes[1].position-10.0).abs()<1e-8);}
    #[test]fn unknown_codes_and_unmapped_axes_are_rejected(){for code in ["G18","M999","G1 Q4","G1 A3","T9","G1 X1 F0"]{assert!(simulate(&request(code)).is_err(),"{code}");}}
    #[test]fn travel_is_reported_instead_of_silently_clamped(){assert!(simulate(&request("G1 X200 F1000")).err().unwrap().contains("exceeds"));}
    #[test]fn combined_incremental_mode_is_applied_before_coordinates(){let r=simulate(&request("G1 X10 F600\nG91 X5\nM30")).unwrap();assert!((r.final_states[0].axes[0].position-15.0).abs()<1e-8);}
    #[test]fn independent_channels_release_waitm_and_keep_own_offsets(){let mut r=request("G55\nG1 X1 F600\nWAITM(7,1,2)\nG1 X2\nM30");r.channels[0].offsets.insert("G55".into(),BTreeMap::from([("X".into(),10.0)]));let mut ch=r.channels[0].clone();ch.id=2;ch.offsets.clear();ch.source="G1 X3 F600\nWAITM(7,2,1)\nM30".into();for a in &mut ch.axes{a.target=format!("{}2",a.target);}r.channels.push(ch);let result=simulate(&r).unwrap();assert!(result.complete);assert!((result.final_states[0].axes[0].position-12.0).abs()<1e-8);assert!((result.final_states[1].axes[0].position-3.0).abs()<1e-8);}
    #[test]fn deadlock_is_reported(){let mut r=request("WAITM(1,1,2)");let mut ch=r.channels[0].clone();ch.id=2;ch.source="WAITM(2,1,2)".into();for a in &mut ch.axes{a.target.push('2');}r.channels.push(ch);assert!(simulate(&r).is_err());}
    #[test]fn program_stop_is_visible_and_requires_explicit_continuation(){let mut r=request("G1 X1 F600\nM0\nG1 X2\nM5 M30");let stopped=simulate(&r).unwrap();assert!(!stopped.complete);assert!(stopped.stop_reason.is_some());assert!((stopped.final_states[0].axes[0].position-1.0).abs()<1e-8);r.continue_stops=true;let done=simulate(&r).unwrap();assert!(done.complete);assert!((done.final_states[0].axes[0].position-2.0).abs()<1e-8);}
    #[test]fn impossible_arc_does_not_silently_disappear(){for source in ["G2 X10 Y10 R1","G3 X10 Y10 I1 J0","G2 X1 Y2"]{assert!(simulate(&request(source)).is_err(),"{source}");}}
    #[test]fn diagonal_path_is_coordinated(){let r=simulate(&request("G1 X20 Y10 F600\nM30")).unwrap();for f in &r.frames{assert!((f.positions["X"]-2.0*f.positions["Y"]).abs()<1e-8);}}

    #[test]fn programmed_feed_controls_timestamps_and_sampling(){
        let fast=simulate(&request("G21 G94 G90\nG1 X60 F600\nM30")).unwrap();
        let slow=simulate(&request("G21 G94 G90\nG1 X60 F300\nM30")).unwrap();
        assert!(fast.complete&&slow.complete);
        assert!(fast.duration>=6.0&&fast.duration<6.2,"{}",fast.duration);
        assert!(slow.duration>=12.0&&slow.duration<12.2,"{}",slow.duration);
        assert!(fast.frames.windows(2).all(|f|(f[1].time-f[0].time-0.02).abs()<1e-8));
        assert!(fast.frames.iter().any(|f|f.channels[0].feed==600.));
    }
    #[test]fn helical_arc_uses_3d_feed_distance_and_reaches_edited_z(){
        let run=|feed:f64,z:f64|{
            let mut r=request(&format!("G21 G17 G90 G94\nG3 X10 Y0 Z{z} I-10 J0 F{feed}\nM30"));
            r.channels[0].axes[0].position=10.;simulate(&r).unwrap()
        };
        let fast=run(1200.,-4.);let slow=run(600.,-4.);
        let expected=((2.*std::f64::consts::PI*10.).powi(2)+16.).sqrt()/20.;
        assert!(fast.complete&&slow.complete);
        assert!((fast.duration-expected).abs()<0.12,"{} expected {}",fast.duration,expected);
        assert!((slow.duration-2.*expected).abs()<0.12,"{}",slow.duration);
        for (z,report) in [(-4.,fast),(-9.,run(1200.,-9.))] {
            let end=report.frames.last().unwrap();assert!((end.positions["Z"]-z).abs()<1e-8);
            assert!((end.positions["X"]-10.).abs()<1e-8);assert!(end.positions["Y"].abs()<1e-8);
            assert!(report.frames.iter().all(|f|((f.positions["X"].powi(2)+f.positions["Y"].powi(2)).sqrt()-10.).abs()<0.006));
        }
    }
    #[test]fn diameter_programming_uses_physical_feed_distance(){
        let mut r=request("G21 G94 G90\nG1 X60 F600\nM30");r.channels[0].axes[0].physical_per_program=0.5;
        let result=simulate(&r).unwrap();assert!(result.complete);assert!(result.duration>=3.0&&result.duration<3.2,"{}",result.duration);
        assert!((result.final_states[0].axes[0].position-60.).abs()<1e-8);
        r.channels[0].axes[0].physical_per_program=0.;assert!(simulate(&r).is_err());
    }

    fn tool_request(source:&str,mode:&str)->Request{
        let mut r=request(source);r.channels[0].tool_change=mode.into();
        r.channels[0].tools=vec![ToolSpec{slot:1,radius:2.,length:30.,cut_length:10.,tip:"tool-3".into()},ToolSpec{slot:2,radius:1.,length:20.,cut_length:8.,tip:"tool-1".into()}];r
    }
    #[test]fn m6_preselection_keeps_old_tool_until_change(){
        let r=simulate(&tool_request("T1\nM6\nG1 X1 F600\nT2\nG1 X2\nM6\nG1 X3\nM30","m6")).unwrap();
        assert!(r.frames.iter().filter(|f|f.channels[0].line==5).all(|f|f.channels[0].tool==1));
        assert!(r.frames.iter().any(|f|f.channels[0].line==7&&f.channels[0].tool==2));
        assert_eq!(r.final_states[0].channels[0].active_tool,2);
    }
    #[test]fn direct_t_and_t0_activate_without_m6_and_combined_m6_precedes_motion(){
        let r=simulate(&tool_request("T1\nG1 X1 F600\nT2\nG1 X2\nT0\nM30","direct")).unwrap();
        assert!(r.frames.iter().any(|f|f.channels[0].line==4&&f.channels[0].tool==2));
        assert_eq!(r.final_states[0].channels[0].active_tool,0);
        let r=simulate(&tool_request("M6 T2 G1 X1 F600\nM30","m6")).unwrap();
        assert!(r.frames.iter().filter(|f|f.positions["X"]>0.).all(|f|f.channels[0].tool==2));
    }
    #[test]fn arc_after_a_work_offset_change_starts_at_the_real_position(){
        let run=|code:&str|{let mut r=request(code);r.channels[0].offsets.insert("G55".into(),BTreeMap::from([("X".into(),10.)]));simulate(&r)};
        let x=|r:&Report|r.final_states[0].axes[0].position;let y=|r:&Report|r.final_states[0].axes[1].position;
        // Machine X5 is work X-5 in G55: centre X-10, end X-15 = machine X-5.
        let r=run("G54 G90\nG1 X5 F600\nG55\nG3 X-15 Y0 I-5 J0\nM30").unwrap();
        assert!(r.complete);assert!((x(&r)+5.).abs()<1e-8,"{}",x(&r));
        assert!(r.frames.iter().all(|f|f.positions["X"]<5.+1e-6&&f.positions["X"]>-5.-1e-6),"no jump to the old work position");
        // The old work position is not a valid start point any more.
        assert!(run("G54 G90\nG1 X5 F600\nG55\nG3 X5 Y0 I-5 J0\nM30").is_err());
        // X still waits for its first move after a Y-only move, and G91 is unchanged.
        let r=run("G54 G90\nG1 X5 F600\nG55\nG1 Y3\nG3 X-15 Y3 I-5 J0\nM30").unwrap();assert!((x(&r)+5.).abs()<1e-8&&(y(&r)-3.).abs()<1e-8);
        let r=run("G54 G90\nG1 X5 F600\nG55\nG91 G1 X1\nG1 X1\nM30").unwrap();assert!((x(&r)-17.).abs()<1e-8,"{}",x(&r));
        // Changing back and forth without moving changes nothing.
        let r=run("G54 G90\nG1 X5 F600\nG55\nG54\nG3 X-5 Y0 I-5 J0\nM30").unwrap();assert!((x(&r)+5.).abs()<1e-8);
    }
    #[test]fn work_offsets_report_frame_and_preserve_machine_datum(){
        let mut r=request("G54\nG1 X2 F600\nG55\nG1 X3\nM30");
        r.channels[0].offsets.insert("G54".into(),BTreeMap::from([("X".into(),10.)]));
        r.channels[0].offsets.insert("G55".into(),BTreeMap::from([("X".into(),20.)]));
        let result=simulate(&r).unwrap();assert!(result.complete);
        assert!(result.frames.iter().any(|f|f.channels[0].wcs=="G54"&&(f.positions["X"]-12.).abs()<1e-8));
        assert!(result.frames.iter().any(|f|f.channels[0].wcs=="G55"&&(f.positions["X"]-23.).abs()<1e-8));
        assert!((result.final_states[0].axes[0].position-23.).abs()<1e-8);
    }

}
