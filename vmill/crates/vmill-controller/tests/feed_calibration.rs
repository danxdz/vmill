//! Virtual feed calibration: physical distance versus programmed G94 feed.
use std::collections::BTreeMap;
use vmill_controller::{simulate,AxisSpec,ChannelSpec,Request};
#[test]
fn known_distances_match_feed_time_and_physical_scaling(){
 let mut csv=String::from("axis,programmed_mm,physical_mm,feed_mm_min,expected_s,simulated_moving_s,total_report_s\n");
 for (axis,scale) in [("Z",1.),("X",0.5)]{
  for distance in [100.,500.]{for feed in [600.,3000.,6000.,10000.,24000.]{
   let expected=distance*scale/feed*60.;
   let request=Request{continue_stops:false,channels:vec![ChannelSpec{
    id:1,source:format!("G21 G94 G90\nG1 {axis}{distance} F{feed}\nM30"),
    axes:vec![AxisSpec{name:axis.into(),target:axis.into(),min:-1000.,max:1000.,position:0.,rotary:false,physical_per_program:scale}],
    tools:vec![],offsets:BTreeMap::new(),tool_change:"direct".into()
   }],files:BTreeMap::new(),macros:BTreeMap::new(),max_seconds:120.};
   let report=simulate(&request).unwrap();assert!(report.complete);
   let moving:f64=report.frames.windows(2).filter(|w|(w[1].positions[axis]-w[0].positions[axis]).abs()>1e-8).map(|w|w[1].time-w[0].time).sum();
   assert!((moving-expected).abs()<=0.020001,"{axis}{distance} F{feed}: expected {expected}s, moving {moving}s");
   assert!((report.frames.last().unwrap().positions[axis]-distance).abs()<1e-8);
   csv.push_str(&format!("{axis},{distance},{},{feed},{expected:.6},{moving:.6},{:.6}\n",distance*scale,report.duration));
  }}
 }
 eprint!("{csv}");
 if let Ok(path)=std::env::var("VMILL_FEED_CALIBRATION_CSV"){std::fs::write(path,csv).unwrap();}
}

#[test]
fn screenshot_program_includes_initial_607_mm_move(){
 let request=Request{continue_stops:false,channels:vec![ChannelSpec{
  id:1,source:"G21 G90 G94\nG1 Z150 F6000\nG1 Z250 F6000\nM30".into(),
  axes:vec![AxisSpec{name:"Z".into(),target:"Z".into(),min:122.,max:757.,position:757.,rotary:false,physical_per_program:1.}],
  tools:vec![],offsets:BTreeMap::new(),tool_change:"direct".into()
 }],files:BTreeMap::new(),macros:BTreeMap::new(),max_seconds:120.};
 let report=simulate(&request).unwrap();assert!(report.complete);
 let moving:f64=report.frames.windows(2).filter(|w|(w[1].positions["Z"]-w[0].positions["Z"]).abs()>1e-8).map(|w|w[1].time-w[0].time).sum();
 assert!((moving-7.07).abs()<0.040001,"Actual moving time: {moving}");
 assert!((report.duration-7.14).abs()<0.020001,"Actual program time: {}",report.duration);
 eprintln!("Screenshot program: {} s total; {} s moving (607 + 100 mm)",report.duration,moving);
}
