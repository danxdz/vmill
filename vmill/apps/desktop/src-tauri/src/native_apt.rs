//! Interpret recovered IBM mill-turn APT without inventing machine coordinates.
//! All positions remain in exporter coordinates. This report never enables playback.
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};

fn values(s: &str) -> Option<Vec<f64>> {
    s.split(',')
        .map(|s| s.trim().parse::<f64>().ok().filter(|x| x.is_finite()))
        .collect()
}
fn station(s: &str) -> Option<u32> {
    let n: f64 = s.trim().parse().ok()?;
    (n.is_finite() && n >= 1. && n <= u32::MAX as f64 && n.fract() == 0.).then_some(n as u32)
}
fn station_value(v: &Value) -> Option<u32> {
    v.as_str().and_then(station).or_else(|| {
        v.as_u64()
            .and_then(|n| u32::try_from(n).ok())
            .filter(|n| *n > 0)
    })
}
fn rows<'a>(v: &'a Value, key: &str) -> impl Iterator<Item = &'a Value> {
    v[key].as_array().into_iter().flatten()
}
fn issue(issues: &mut BTreeSet<String>, text: &str) {
    issues.insert(text.into());
}

struct Parser<'a> {
    package: &'a Value,
    trusted: bool,
    ibm: bool,
    multax: bool,
    definitions: BTreeMap<u32, Value>,
    events: Vec<Value>,
    issues: BTreeSet<String>,
    tool: Value,
    origin: Value,
    feed: Value,
    cycle: Value,
    compensation: String,
    rapid: bool,
    previous: Option<Value>,
    normal: Value,
    gotos: usize,
    arcs: usize,
    cycles: usize,
    loads: usize,
}
impl<'a> Parser<'a> {
    fn new(package: &'a Value, trusted: bool, ibm: bool) -> Self {
        Self {
            package,
            trusted,
            ibm,
            multax: false,
            definitions: BTreeMap::new(),
            events: vec![],
            issues: BTreeSet::new(),
            tool: Value::Null,
            origin: Value::Null,
            feed: Value::Null,
            cycle: Value::Null,
            compensation: "OFF".into(),
            rapid: false,
            previous: None,
            normal: Value::Null,
            gotos: 0,
            arcs: 0,
            cycles: 0,
            loads: 0,
        }
    }
    fn emit(&mut self, line: usize, raw: &str, kind: &str, detail: Value) {
        self.events
            .push(json!({"line":line,"raw":raw,"kind":kind,"detail":detail,
            "tool":self.tool,"origin":self.origin,"feed":self.feed,
            "compensation":self.compensation,"machine_targets":null}));
    }
    fn parse(&mut self, line: usize, raw: &str) {
        let (command, argument) = raw.split_once('/').unwrap_or((raw, ""));
        let command = command.trim().to_ascii_uppercase();
        let args: Vec<_> = argument.split(',').map(str::trim).collect();
        match command.as_str() {
            "PPRINT" | "CLPRNT" | "SPINDL" | "CUTTER" | "AUTOPS" => {
                self.emit(
                    line,
                    raw,
                    "metadata",
                    json!({"command":command,"arguments":args}),
                );
            }
            "UNITS" => {
                self.previous = None;
                self.emit(line, raw, "units", json!({"declaration":argument}));
                issue(
                    &mut self.issues,
                    "Exporter length units must be verified before scaling positions",
                );
            }
            "MULTAX" => {
                self.multax = argument == "ON";
                self.previous = None;
                self.emit(line, raw, "multiaxis", json!({"mode":argument}));
                if argument != "OFF" {
                    issue(
                        &mut self.issues,
                        "Multiaxis orientation requires a verified kinematic solver",
                    );
                }
            }
            "ORIGIN" => {
                let origin_number = args.iter().find_map(|s| station(s));
                let offsets = if args.len() >= 5 {
                    values(&args[args.len() - 3..].join(","))
                } else {
                    None
                };
                self.origin = json!({"arguments":args,"origin_number":origin_number,
                    "declared_offset":offsets,"transform_to_machine":null});
                self.previous = None;
                self.emit(line, raw, "frame", self.origin.clone());
                issue(
                    &mut self.issues,
                    "ORIGIN/MANUAL identifiers and offsets are not a verified machine frame",
                );
            }
            "TOOLNO" => {
                // IBM spindle-part: ORDER,TYPE,LOADTL,...PILOT,...
                // IBM spindle-tool: LOADTL,TYPE,DIAMETER,... (MULTAX/ON).
                let number = args.first().and_then(|s| station(s));
                let native_station = if self.multax {
                    number
                } else {
                    args.get(2).and_then(|s| station(s))
                };
                let definition = json!({"exporter_number":number,"native_station":native_station,
                    "pilot":if self.multax {None}else{args.get(4).and_then(|s|station(s))},
                    "operation_type":args.get(1),"arguments":args});
                if let Some(number) = number {
                    self.definitions.insert(number, definition.clone());
                }
                self.emit(line, raw, "tool_definition", definition);
            }
            "LOADTL" => {
                self.loads += 1;
                self.previous = None;
                self.rapid = false;
                self.feed = Value::Null;
                self.cycle = Value::Null;
                self.compensation = "OFF".into();
                self.normal = Value::Null;
                let number = args.first().and_then(|s| station(s));
                let definition = number
                    .and_then(|n| self.definitions.get(&n))
                    .cloned()
                    .unwrap_or(Value::Null);
                let native_station = if self.ibm {
                    station_value(&definition["native_station"])
                } else {
                    None
                };
                // The second LOADTL argument is OSETNO, not the native tool station.
                let offset = args.get(1).and_then(|s| station(s));
                let matches: Vec<_> = rows(self.package, "tools")
                    .filter(|t| {
                        native_station.is_some() && station_value(&t["t"]) == native_station
                    })
                    .collect();
                let mounts: Vec<_> = rows(&self.package["mounting"], "tools")
                    .filter(|t| {
                        t["logical_position"].as_str()
                            == native_station.map(|s| format!("T{s}")).as_deref()
                    })
                    .collect();
                let mounting_identity =
                    self.package["mounting"]["cam_document_id"] == self.package["cam_document_id"];
                let native_key =
                    if self.trusted && mounting_identity && matches.len() == 1 && mounts.len() == 1
                    {
                        mounts[0]["native_key"].clone()
                    } else {
                        Value::Null
                    };
                let status = if !self.trusted {
                    "source_unverified"
                } else if matches.len() != 1 {
                    "missing_or_ambiguous_station"
                } else {
                    "station_matched"
                };
                self.tool = json!({"exporter_number":number,"station":native_station,"offset_number":offset,
                    "pilot":definition["pilot"],"status":status,
                    "asset":if self.trusted && matches.len()==1 {matches[0]["asset"].clone()}else{Value::Null},
                    "native_key":native_key,"mount_verified":false});
                if number.is_none() || native_station.is_none() {
                    issue(
                        &mut self.issues,
                        "LOADTL requires a matching IBM TOOLNO definition",
                    );
                }
                if status != "station_matched" {
                    issue(
                        &mut self.issues,
                        "Tool station cannot be linked uniquely within the same CAM revision",
                    );
                }
                issue(
                    &mut self.issues,
                    "Native tool mount, active cutting point and turret indexing remain unverified",
                );
                self.emit(line, raw, "tool_change", self.tool.clone());
            }
            "FEDRAT" => {
                let rate = args
                    .first()
                    .and_then(|s| s.parse::<f64>().ok())
                    .filter(|x| x.is_finite() && *x > 0.);
                self.feed = json!({"value":rate,"units":args.get(1)});
                self.rapid = false;
                if rate.is_none() {
                    issue(&mut self.issues, "Invalid feed rate");
                }
                self.emit(line, raw, "feed", self.feed.clone());
            }
            "RAPID" => {
                self.rapid = true;
            }
            "FROM" | "GOTO" => {
                if command == "GOTO" {
                    self.gotos += 1;
                }
                let Some(v) = values(argument).filter(|v| v.len() == 3 || v.len() == 6) else {
                    self.previous = None;
                    self.rapid = false;
                    issue(&mut self.issues, "Malformed FROM/GOTO coordinates");
                    self.emit(line, raw, "invalid", Value::Null);
                    return;
                };
                let cycle_point = !self.cycle.is_null() && command == "GOTO";
                let layout = if self.ibm && v.len() == 3 {
                    "part_zxy"
                } else if self.ibm && cycle_point && v.len() == 6 {
                    "part_xyz_cycle_surface"
                } else if v.len() == 3 {
                    "exporter_3d"
                } else {
                    "exporter_tool_axis_6d"
                };
                let part = if layout == "part_zxy" {
                    json!([v[1], v[2], v[0]])
                } else if layout == "part_xyz_cycle_surface" {
                    json!(&v[..3])
                } else {
                    Value::Null
                };
                let orientation = if v.len() == 6 {
                    json!(&v[3..])
                } else {
                    Value::Null
                };
                if v.len() == 6 {
                    let norm = v[3..].iter().map(|n| n * n).sum::<f64>().sqrt();
                    if (norm - 1.).abs() > 1e-5 {
                        issue(&mut self.issues, "Invalid tool-axis direction");
                    }
                }
                let point = json!({"position":&v[..3],"part_position":part,"tool_axis":orientation,"layout":layout,"origin":self.origin});
                let same_frame = self.previous.as_ref().is_some_and(|p| {
                    p["layout"] == point["layout"] && p["origin"] == point["origin"]
                });
                let from = if same_frame {
                    self.previous.clone().unwrap()
                } else {
                    Value::Null
                };
                let kind = if command == "FROM" {
                    "start_position"
                } else if !self.cycle.is_null() {
                    "cycle_location"
                } else {
                    "position"
                };
                if kind == "cycle_location" {
                    self.cycles += 1;
                }
                let mode = if self.rapid {
                    "rapid"
                } else if !self.feed.is_null() {
                    "feed"
                } else {
                    "unspecified"
                };
                self.emit(line,raw,kind,json!({"from":if command=="FROM"||kind=="cycle_location" {Value::Null}else{from},
                    "to":point,"mode":mode,"cycle":self.cycle,"length_units":"exporter_defined"}));
                self.previous = if kind == "cycle_location" {
                    None
                } else {
                    Some(point)
                };
                self.rapid = false;
            }
            "INDIRV" => {
                self.normal = values(argument)
                    .filter(|v| v.len() == 3)
                    .map_or(Value::Null, |v| json!(v));
                self.emit(
                    line,
                    raw,
                    "direction",
                    json!({"vector":self.normal,"interpretation":"exporter_defined"}),
                );
                // No assumption that INDIRV is an arc normal or tangent.
            }
            "TLON,GOFWD" => {
                self.arcs += 1;
                self.emit(
                    line,
                    raw,
                    "implicit_arc",
                    json!({"start":self.previous,"direction":self.normal,
                    "geometry":turn_arc(argument,self.ibm),"interpolation":null}),
                );
                self.previous = None;
                self.rapid = false;
                issue(&mut self.issues,"Implicit GOFWD circles require exporter direction and endpoint semantics; no straight chord substituted");
            }
            "CYCLE" => {
                self.previous = None;
                self.rapid = false;
                if argument == "OFF" {
                    self.cycle = Value::Null;
                } else {
                    self.cycle = json!({"type":args.first(),"parameters":&args[1..],"parameter_units":"exporter_defined",
                        "named":if self.ibm {drill_fields(&args)}else{Value::Null}});
                    if self.cycle["named"].is_null() {
                        issue(&mut self.issues, "Unsupported cycle definition");
                    }
                    issue(&mut self.issues,"Cycle expansion, retract reference and machine-axis motion remain unvalidated");
                }
                self.emit(line, raw, "cycle", self.cycle.clone());
            }
            "GOHOME" => {
                self.previous = None;
                self.rapid = false;
                self.emit(line, raw, "home", json!({"axis":argument,"joint":null}));
                issue(
                    &mut self.issues,
                    "GOHOME axis labels are not native mechanism joint identities",
                );
            }
            "CUTCOM" => {
                self.compensation = argument.into();
                self.previous = None;
                self.emit(line, raw, "compensation", json!({"mode":argument}));
                if argument != "OFF" {
                    issue(
                        &mut self.issues,
                        "CUTCOM requires verified tool compensation before physical motion",
                    );
                }
            }
            "END" | "FINI" => {
                self.previous = None;
                self.emit(line, raw, "end", Value::Null);
            }
            _ => {
                self.previous = None;
                self.rapid = false;
                self.emit(line, raw, "unsupported", json!({"command":command}));
                issue(
                    &mut self.issues,
                    "Unsupported APT command; adjacent positions must not be joined",
                );
            }
        }
    }
    fn file(mut self, text: &str, path: &str) -> Value {
        if text.len() > 10_000_000 {
            return json!({"path":path,"events":[],"blockers":["APT text exceeds 10 MB"],"playback_ready":false});
        }
        let mut pending = String::new();
        let mut first = 0;
        for (i, line) in text.trim_start_matches('\u{feff}').lines().enumerate() {
            let line = line.trim();
            if line.is_empty() || line.starts_with("$$") {
                continue;
            }
            if pending.is_empty() {
                first = i + 1;
            }
            let continued = line.ends_with('$');
            pending.push_str(line.trim_end_matches('$'));
            if !continued {
                self.parse(first, &pending);
                pending.clear();
                if self.events.len() > 100_000 {
                    issue(&mut self.issues, "APT event limit exceeded");
                    break;
                }
            }
        }
        if !pending.is_empty() {
            issue(&mut self.issues, "Unterminated APT continuation");
        }
        if self.gotos == 0 {
            issue(&mut self.issues, "No GOTO positions in APT source");
        }
        if !self.cycle.is_null() {
            issue(&mut self.issues, "APT source ends with an active cycle");
        }
        issue(&mut self.issues,"Length scaling, six-value frame selection and native joint binding require verification");
        json!({"path":path,"goto_records":self.gotos,"implicit_arcs":self.arcs,
            "cycle_locations":self.cycles,"tool_changes":self.loads,"events":self.events,
            "blockers":self.issues,"playback_ready":false})
    }
}
pub(super) fn analyze(package: &Value) -> Value {
    let apt = &package["trajectories"]["native_apt"];
    if apt.is_null() {
        return Value::Null;
    }
    let revision = package["cam_document_id"]
        .as_str()
        .filter(|s| !s.is_empty());
    let identity = revision.is_some() && apt["cam_document_id"].as_str() == revision;
    let trusted = identity && apt["status"] == "exported" && apt["source_state_preserved"] == true;
    let ibm = apt["exporter"].as_str().is_some_and(|s| {
        s.replace('\\', "/").rsplit('/').next() == Some("TopSolid_Apt_IBMmillturn.ini")
    });
    let mut blockers = BTreeSet::<String>::new();
    if !ibm {
        issue(
            &mut blockers,
            "Unsupported or unidentified APT exporter; IBM semantics are not assumed",
        );
    }
    if !identity {
        issue(
            &mut blockers,
            "APT and CAM package revision identities differ or are missing",
        );
    }
    if !trusted {
        issue(
            &mut blockers,
            "APT source state or export status is unverified",
        );
    }
    // An operation list establishes source membership, not boundaries in merged APT.
    let mut files = Vec::new();
    for file in rows(apt, "files") {
        if let Some(text) = file["text"].as_str() {
            let report =
                Parser::new(package, trusted, ibm).file(text, file["path"].as_str().unwrap_or(""));
            for b in rows(&report, "blockers").filter_map(Value::as_str) {
                issue(&mut blockers, b);
            }
            files.push(report);
        } else {
            issue(
                &mut blockers,
                "Embedded APT text missing; paths are never read from the package",
            );
        }
    }
    if files.is_empty() {
        issue(&mut blockers, "No embedded APT source available");
    }
    json!({"schema":"vmill-apt-mapping/1","cam_document_id":package["cam_document_id"],
        "source_verified":trusted,"exporter_profile":if ibm {"TopSolid IBM mill-turn"}else{"unknown"},"coordinate_space":"exporter_native","files":files,
        "operation_keys":apt["operation_keys"],"operation_boundaries_verified":false,
        "blockers":blockers,"playback_ready":false})
}

fn clause(argument: &str, name: &str) -> Option<Vec<f64>> {
    let (_, tail) = argument.split_once(&format!("({name}/"))?;
    values(tail.split_once(')')?.0)
}
fn turn_arc(argument: &str, ibm: bool) -> Value {
    if !ibm {
        return json!({"raw":argument});
    }
    let Some(c) = clause(argument, "CIRCLE").filter(|v| v.len() == 4 && v[3] > 0.) else {
        return json!({"raw":argument,"valid":false});
    };
    let Some(l) = clause(argument, "LINE").filter(|v| v.len() == 6) else {
        return json!({"raw":argument,"valid":false});
    };
    let center_matches = (0..3).all(|i| (c[i] - l[i]).abs() < 1e-5);
    json!({"raw":argument,"center_zxy":&c[..3],"center_part_xyz":[c[1],c[2],c[0]],
        "endpoint_zxy":&l[3..],"endpoint_part_xyz":[l[4],l[5],l[3]],"radius":c[3],
        "long_arc":argument.contains(",ON,2,INTOF,"),
        "center_matches_line":center_matches,"direction_verified":false})
}
fn drill_fields(args: &[&str]) -> Value {
    if args.len() != 9 || args[0] != "DRILL" {
        return Value::Null;
    }
    let Some(n) = values(&args[1..8].join(","))
        .filter(|v| v[0] > 0. && v[1] >= 0. && v[2] == 0. && v[3] >= 0. && v[5] > 0. && v[6] >= 0.)
    else {
        return Value::Null;
    };
    // Names come from the installed IBM template, not guessed G-code positions.
    json!({"depth_from_surface":n[0],"safety_distance":n[1],"reserved":n[2],
        "dwell":n[3],"apt_cycle_retract":n[4],"feed":n[5],"rpm":n[6],"coolant":args[8],
        "surface_from_cycle_goto":true,"retract_reference_verified":false})
}

#[cfg(test)]
mod tests {
    use super::*;
    fn package(text: &str) -> Value {
        json!({"cam_document_id":"rev31","tools":[{"t":"4","asset":"tool4"},{"t":"1","asset":"tool1"}],
        "mounting":{"cam_document_id":"rev31","tools":[{"logical_position":"T4","native_key":"rev31#999"}]},
        "trajectories":{"native_apt":{"cam_document_id":"rev31","exporter":"TopSolid_Apt_IBMmillturn.ini","status":"exported","source_state_preserved":true,
            "files":[{"path":"NativeAPT/test.apt","text":text}]}}})
    }
    fn events(report: &Value) -> &Vec<Value> {
        report["files"][0]["events"].as_array().unwrap()
    }
    #[test]
    fn station_is_not_exporter_ordinal_and_revision_must_match() {
        let mut p = package("TOOLNO/1,TURN,4,1.,3\nLOADTL/1,99,NOTE\nGOTO/1,2,3");
        let r = analyze(&p);
        assert_eq!(events(&r)[1]["tool"]["asset"], "tool4");
        assert_eq!(events(&r)[1]["tool"]["offset_number"], 99);
        assert_eq!(events(&r)[1]["tool"]["native_key"], "rev31#999");
        p["trajectories"]["native_apt"]["cam_document_id"] = json!("rev30");
        let r = analyze(&p);
        assert!(events(&r)[1]["tool"]["asset"].is_null());
        assert_eq!(r["source_verified"], false);
        p["trajectories"]["native_apt"]["cam_document_id"] = json!("rev31");
        p["tools"]
            .as_array_mut()
            .unwrap()
            .push(json!({"t":"4","asset":"duplicate"}));
        assert!(events(&analyze(&p))[1]["tool"]["asset"].is_null());
    }
    #[test]
    fn rapid_is_one_shot_and_frames_never_bridge() {
        let r=analyze(&package("FEDRAT/0.2,MMPR\nFROM/0,0,0\nRAPID\nGOTO/1,0,0\nGOTO/2,0,0\nGOTO/2,0,0,0,0,1\nORIGIN/MANUAL,54\nGOTO/3,0,0,0,0,1"));
        let e = events(&r);
        assert_eq!(e[2]["detail"]["mode"], "rapid");
        assert_eq!(e[3]["detail"]["mode"], "feed");
        assert_eq!(e[3]["detail"]["from"]["position"], json!([1., 0., 0.]));
        assert_eq!(e[3]["detail"]["to"]["part_position"], json!([0., 0., 2.]));
        assert!(e[4]["detail"]["from"].is_null());
        assert!(e[6]["detail"]["from"].is_null());
        assert_eq!(r["playback_ready"], false);
    }
    #[test]
    fn arcs_cycles_homes_and_unknown_commands_break_segments() {
        let r=analyze(&package("FROM/1,0,0\nTLON,GOFWD/(CIRCLE/0,0,0,1),ON,$\n(LINE/0,0,0,0,1,0)\nGOTO/2,0,0\nCYCLE/DRILL,40.3,2,0,0.,0,595,3500,FLOOD\nGOTO/0,0,0.5,0,0,1\nCYCLE/OFF\nGOHOME/XAXIS\nGOTO/4,0,0\nMYSTERY/1\nGOTO/5,0,0"));
        let e = events(&r);
        assert_eq!(r["files"][0]["implicit_arcs"], 1);
        assert!(e[1]["raw"].as_str().unwrap().contains("(LINE/"));
        assert!(e[2]["detail"]["from"].is_null());
        assert_eq!(e[4]["kind"], "cycle_location");
        assert_eq!(e[3]["detail"]["parameters"][0], "40.3");
        assert_eq!(e[3]["detail"]["named"]["depth_from_surface"], 40.3);
        assert_eq!(
            e[1]["detail"]["geometry"]["endpoint_part_xyz"],
            json!([1., 0., 0.])
        );
        assert!(e[7]["detail"]["from"].is_null());
        assert!(e[9]["detail"]["from"].is_null());
    }
    #[test]
    fn malformed_and_missing_inputs_fail_closed() {
        for text in ["GOTO/NaN,0,0", "GOTO/1,,3", "GOTO/1,2", "GOTO/1,2,3,$"] {
            let r = analyze(&package(text));
            assert!(!r["blockers"].as_array().unwrap().is_empty());
            assert_eq!(r["playback_ready"], false);
        }
        assert!(analyze(&json!({})).is_null());
        let mut p = package("");
        p["trajectories"]["native_apt"]["files"][0]["text"] = Value::Null;
        assert!(analyze(&p)["files"].as_array().unwrap().is_empty());
    }

    #[test]
    fn profile_and_tool_definition_guards() {
        let p = package("MULTAX/ON\nTOOLNO/4,MILL,12,6,0,50\nLOADTL/4,NOTE");
        let r = analyze(&p);
        assert_eq!(events(&r)[2]["tool"]["asset"], "tool4");
        let mut p = package("TOOLNO/1,TURN,4,1.,3\nLOADTL/1,99,NOTE");
        p["trajectories"]["native_apt"]["exporter"] = json!("Other_Apt.ini");
        assert!(events(&analyze(&p))[1]["tool"]["asset"].is_null());
        let p = package("LOADTL/1,4,NOTE");
        assert!(events(&analyze(&p))[0]["tool"]["asset"].is_null());
        let p = package("CYCLE/DRILL,40.3,2,0,0.,0,595,3500,FLOOD\nGOTO/0,0,0.5,0,0,1\nCYCLE/OFF");
        assert_eq!(
            events(&analyze(&p))[1]["detail"]["to"]["part_position"],
            json!([0., 0., 0.5])
        );
    }

    #[test]
    fn real_op10_preserves_all_positions_arcs_cycles_and_sections() {
        let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../..");
        // Local CAM exports are not in Git; a fresh clone cannot run this check.
        let Ok(bytes) =
            std::fs::read(root.join("imports/OP10-shared-APT-validation/export-validation.json"))
        else {
            eprintln!("SKIPPED: local OP10 export is missing");
            return;
        };
        let p: Value = serde_json::from_slice(&bytes).unwrap();
        let source = p["files"][0]["text"].as_str().unwrap();
        let mut pkg = package(source);
        pkg["cam_document_id"] = p["cam_document_id"].clone();
        pkg["trajectories"]["native_apt"] = p;
        // No revision 30 geometry/metadata is substituted for revision 31 source.
        pkg["tools"] = json!([]);
        pkg["mounting"] = Value::Null;
        let r = analyze(&pkg);
        let f = &r["files"][0];
        assert_eq!(f["goto_records"], 138);
        assert_eq!(f["implicit_arcs"], 7);
        assert_eq!(f["cycle_locations"], 2);
        assert_eq!(f["tool_changes"], 7);
        assert_eq!(r["playback_ready"], false);
        let es = events(&r);
        let cycle: Vec<_> = es
            .iter()
            .filter(|e| e["kind"] == "cycle")
            .filter(|e| !e["detail"].is_null())
            .collect();
        assert_eq!(cycle[0]["detail"]["named"]["depth_from_surface"], 40.3);
        assert_eq!(cycle[1]["detail"]["named"]["safety_distance"], 2.);
        let first = es.iter().find(|e| e["kind"] == "position").unwrap();
        assert_eq!(
            first["detail"]["to"]["part_position"],
            json!([113.87717, 0., 6.33333])
        );
        assert!(events(&r).iter().all(|e| e["machine_targets"].is_null()));
        assert!(!events(&r)
            .iter()
            .any(|e| e["kind"] == "unsupported" || e["kind"] == "invalid"));
    }
}
