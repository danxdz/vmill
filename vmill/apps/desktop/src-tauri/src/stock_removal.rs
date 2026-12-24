//! Removal jobs have their own lock and cancellation token. Never hold the
//! machine state lock while cutting or triangulating stock.
use std::collections::BTreeMap;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc, Mutex,
};
use tauri::{ipc::Response, State};
use vmill_stock::{MeshDelta, Primitive, Sample, Spec, Stock};
#[derive(Default)]
pub(super) struct RemovalService(Mutex<Manager>);
#[derive(Default)]
struct Manager {
    latest: BTreeMap<String,u64>,
    sessions: BTreeMap<String,Arc<Session>>,
}
struct Session {
    id: u64,
    cancelled: AtomicBool,
    stock: Mutex<Stock>,
}
fn configure(
    service: &RemovalService,
    id: u64,
    lane: &str,
    spec: Spec,
    samples: Vec<Sample>,
    primitives:Option<Vec<Primitive>>,
) -> Result<(), String> {
    if !matches!(lane,"live"|"result"|"offline"|"playback") {return Err("Invalid stock lane".into());}
    let mut stock = Stock::new(spec, samples)?;
    if let Some(path)=primitives { stock.set_primitives(path)?; }
    let mut manager = service
        .0
        .lock()
        .map_err(|_| "Stock service lock unavailable")?;
    if id <= *manager.latest.get(lane).unwrap_or(&0) {
        return Err("Superseded stock configuration".into());
    }
    if let Some(old) = manager.sessions.remove(lane) {
        old.cancelled.store(true, Ordering::Release);
    }
    manager.latest.insert(lane.into(),id);
    manager.sessions.insert(lane.into(),Arc::new(Session {
        id,
        cancelled: AtomicBool::new(false),
        stock: Mutex::new(stock),
    }));
    Ok(())
}
#[tauri::command]
pub(super) fn stock_configure(
    service: State<'_, RemovalService>,
    id: u64,
    spec: Spec,
    samples: Vec<Sample>,
    primitives:Option<Vec<Primitive>>,
    lane:Option<String>,
) -> Result<(), String> {
    configure(&service, id, lane.as_deref().unwrap_or("live"), spec, samples, primitives)
}
#[tauri::command]
pub(super) fn stock_cancel(service: State<'_, RemovalService>, id: u64, lane:Option<String>) -> Result<(), String> {
    let lane=lane.as_deref().unwrap_or("live");
    if !matches!(lane,"live"|"result"|"offline"|"playback") {return Err("Invalid stock lane".into());}
    let mut manager=service.0.lock().map_err(|_|"Stock service lock unavailable")?;
    let latest=manager.latest.entry(lane.into()).or_default();*latest=(*latest).max(id);
    if manager.sessions.get(lane).is_some_and(|s|s.id==id) {
        if let Some(old)=manager.sessions.remove(lane){old.cancelled.store(true,Ordering::Release);}
    }
    Ok(())
}

fn packet(m: MeshDelta, cut_ms: f64, mesh_ms: f64, tolerance: Option<f64>) -> Vec<u8> {
    m.encode_compact_packet(cut_ms,mesh_ms,tolerance)
}
#[tauri::command]
pub(super) async fn stock_seek(
    service: State<'_, RemovalService>,
    id: u64,
    time: f64,
    full:Option<bool>,
    lane:Option<String>,
) -> Result<Response, String> {
    let session = {
        let manager = service
            .0
            .lock()
            .map_err(|_| "Stock service lock unavailable")?;
        manager
            .sessions
            .get(lane.as_deref().unwrap_or("live"))
            .filter(|s| s.id == id)
            .cloned()
            .ok_or("Stock session was superseded")?
    };
    let bytes = tauri::async_runtime::spawn_blocking(move || {
        let cancelled = || session.cancelled.load(Ordering::Acquire);
        if cancelled() {
            return Err("Stock calculation cancelled".into());
        }
        let mut stock = session
            .stock
            .lock()
            .map_err(|_| "Stock session lock unavailable")?;
        let start = std::time::Instant::now();
        stock.seek(time, &cancelled)?;
        let cut_ms = start.elapsed().as_secs_f64() * 1000.;
        let start = std::time::Instant::now();
        if full.unwrap_or(false) {stock.resend_mesh();}
        let mesh = stock.mesh_delta(&cancelled)?;
        let mesh_ms = start.elapsed().as_secs_f64() * 1000.;
        if cancelled() {
            return Err("Stock calculation cancelled".into());
        }
        Ok::<_, String>(packet(mesh, cut_ms, mesh_ms, stock.path_tolerance()))
    })
    .await
    .map_err(|e| e.to_string())??;
    Ok(Response::new(bytes))
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    #[ignore="manual complete NC-to-stock streaming benchmark"]
    fn direct_path_streaming_benchmark() {
        let request:vmill_controller::Request=serde_json::from_str(include_str!("../../../../examples/material-removal.vmill-nc.json")).unwrap();
        let report=vmill_controller::simulate(&request).unwrap();assert!(report.complete);
        let path:Vec<Primitive>=serde_json::from_value(serde_json::to_value(report.cut_primitives.as_ref().unwrap()).unwrap()).unwrap();
        let samples:Vec<Sample>=serde_json::from_value(serde_json::to_value(&report.cut_samples).unwrap()).unwrap();
        for (direct,delta) in [(false,false),(true,false),(true,true)] {
            let mut stock=Stock::new(Spec {size:[80.,60.,20.],center:[0.,0.,-10.],cell:0.05},samples.clone()).unwrap();
            if direct {stock.set_primitives(path.clone()).unwrap();}
            let start=std::time::Instant::now();let mut mesh_seconds=0.;let mut bytes=0;
            for i in 0..=220 {
                stock.seek(report.duration*i as f64/220.,&||false).unwrap();
                let m=std::time::Instant::now();
                if delta {let update=stock.mesh_delta(&||false).unwrap();bytes+=80+update.tiles.iter().map(|(_,m)|16+4*(m.positions.len()+m.indices.len())).sum::<usize>();}
                else {let m=stock.mesh(&||false).unwrap();bytes+=80+4*(m.positions.len()+m.indices.len());}
                mesh_seconds+=m.elapsed().as_secs_f64();
            }
            println!("direct={direct} delta={delta} updates=221 total_seconds={:.3} mesh_seconds={mesh_seconds:.3} bytes={bytes} primitives={} samples={}",start.elapsed().as_secs_f64(),path.len(),samples.len());
        }
    }
    #[test]
    fn controller_helix_primitives_reach_stock_service_without_sampled_chords() {
        let request:vmill_controller::Request=serde_json::from_str(include_str!("../../../../examples/material-removal.vmill-nc.json")).unwrap();
        let report=vmill_controller::simulate(&request).unwrap();assert!(report.complete);
        let path:Vec<Primitive>=serde_json::from_value(serde_json::to_value(report.cut_primitives.as_ref().unwrap()).unwrap()).unwrap();
        assert!(path.iter().filter(|p|p.arc.is_some()).count()>=10);
        assert!(path.len()<report.cut_samples.len()/10);
        let service=RemovalService::default();configure(&service,1,"live",Spec {size:[80.,60.,20.],center:[0.,0.,-10.],cell:0.25},vec![],Some(path)).unwrap();
        let session=service.0.lock().unwrap().sessions.get("live").cloned().unwrap();let mut stock=session.stock.lock().unwrap();
        stock.seek(report.duration,&||false).unwrap();let expected=stock.mesh(&||false).unwrap().after;
        assert!(stock.intervals(stock.nx/2,stock.ny/2).is_empty());
        stock.seek(0.,&||false).unwrap();for i in 1..=89 {stock.seek(report.duration*i as f64/89.,&||false).unwrap();}
        let actual=stock.mesh(&||false).unwrap().after;assert!((expected-actual).abs()<1e-6,"{expected} {actual}");
        assert_eq!(stock.path_tolerance(),Some(0.005));
    }
    #[test]
    fn replacing_a_job_cancels_the_old_session_without_a_machine_lock() {
        let service = RemovalService::default();
        let spec = Spec {
            size: [2., 2., 2.],
            center: [0.; 3],
            cell: 0.1,
        };
        configure(&service, 1, "live", spec.clone(), vec![], None).unwrap();
        let old = service.0.lock().unwrap().sessions.get("live").cloned().unwrap();
        configure(&service, 2, "live", spec.clone(), vec![], None).unwrap();
        assert!(old.cancelled.load(Ordering::Acquire));
        assert!(configure(&service, 1, "live", spec, vec![], None).is_err());
    }
    #[test]
    fn live_and_result_jobs_are_independent_and_replacement_is_lane_local() {
        let service=RemovalService::default();let spec=Spec{size:[2.;3],center:[0.;3],cell:0.1};
        configure(&service,2,"live",spec.clone(),vec![],None).unwrap();
        let live=service.0.lock().unwrap().sessions["live"].clone();
        // A slower, earlier request in another lane remains valid.
        configure(&service,1,"result",spec.clone(),vec![],None).unwrap();
        let result=service.0.lock().unwrap().sessions["result"].clone();
        assert!(!live.cancelled.load(Ordering::Acquire));
        configure(&service,3,"result",spec.clone(),vec![],None).unwrap();
        assert!(result.cancelled.load(Ordering::Acquire));assert!(!live.cancelled.load(Ordering::Acquire));
        assert!(configure(&service,4,"unknown",spec,vec![],None).is_err());
    }
    #[test]
    fn optimized_encoder_matches_previous_wire_format() {
        let stock=Stock::new(Spec{size:[2.;3],center:[0.;3],cell:0.1},vec![]).unwrap();
        let m=stock.mesh_delta(&||false).unwrap();
        fn old_packet(m:&MeshDelta,cut_ms:f64,mesh_ms:f64,tolerance:Option<f64>)->Vec<u8>{
    let mut bytes=Vec::with_capacity(80+m.tiles.iter().map(|(_,t)|16+4*(t.positions.len()+t.indices.len())).sum::<usize>());
    for word in [0x5653544bu32,2,m.tiles.len() as u32,m.tile_count as u32] { bytes.extend(word.to_le_bytes()); }
    for value in [m.before,m.after,m.time,m.cell,m.allocated_bytes as f64,cut_ms,mesh_ms,tolerance.unwrap_or(f64::NAN)] { bytes.extend(value.to_le_bytes()); }
    for (id,tile) in &m.tiles {
        for word in [*id as u32,tile.positions.len() as u32,tile.indices.len() as u32,0] { bytes.extend(word.to_le_bytes()); }
        for value in &tile.positions { bytes.extend(value.to_le_bytes()); }
        for value in &tile.indices { bytes.extend(value.to_le_bytes()); }
    }
    bytes
        }
        assert_eq!(m.encode_packet(1.25,2.5,None),old_packet(&m,1.25,2.5,None));
        assert_eq!(m.encode_packet(1.25,2.5,Some(0.001)),old_packet(&m,1.25,2.5,Some(0.001)));
    }
    #[test]
    #[ignore="manual optimized transport encoding benchmark"]
    fn transport_encoding_benchmark() {
        let m=MeshDelta{tiles:vec![(0,vmill_stock::Mesh{positions:vec![0.;900_000],indices:vec![0;300_000],before:1.,after:1.,time:0.,cell:0.05,allocated_bytes:0})],tile_count:1,before:1.,after:1.,time:0.,cell:0.05,allocated_bytes:0};
        fn old_packet(m:&MeshDelta,cut_ms:f64,mesh_ms:f64,tolerance:Option<f64>)->Vec<u8>{
    let mut bytes=Vec::with_capacity(80+m.tiles.iter().map(|(_,t)|16+4*(t.positions.len()+t.indices.len())).sum::<usize>());
    for word in [0x5653544bu32,2,m.tiles.len() as u32,m.tile_count as u32] { bytes.extend(word.to_le_bytes()); }
    for value in [m.before,m.after,m.time,m.cell,m.allocated_bytes as f64,cut_ms,mesh_ms,tolerance.unwrap_or(f64::NAN)] { bytes.extend(value.to_le_bytes()); }
    for (id,tile) in &m.tiles {
        for word in [*id as u32,tile.positions.len() as u32,tile.indices.len() as u32,0] { bytes.extend(word.to_le_bytes()); }
        for value in &tile.positions { bytes.extend(value.to_le_bytes()); }
        for value in &tile.indices { bytes.extend(value.to_le_bytes()); }
    }
    bytes
        }
        let start=std::time::Instant::now();let reference=old_packet(&m,1.,2.,None);let old=start.elapsed();
        let start=std::time::Instant::now();let next=m.encode_packet(1.,2.,None);let optimized=start.elapsed();
        assert_eq!(reference,next);println!("transport_bytes={} old_host_ms={:.3} optimized_core_ms={:.3}",next.len(),old.as_secs_f64()*1000.,optimized.as_secs_f64()*1000.);
    }
    #[test]
    fn binary_packet_preserves_geometry_and_double_precision_metadata() {
        let mut s = Stock::new(
            Spec {
                size: [2.; 3],
                center: [0.; 3],
                cell: 0.1,
            },
            vec![],
        )
        .unwrap();
        s.seek(0., &|| false).unwrap();
        let m = s.mesh_delta(&|| false).unwrap();
        let n = m.tiles.len();
        let bytes = packet(m, 1.25, 2.5, None);
        assert_eq!(
            u32::from_le_bytes(bytes[0..4].try_into().unwrap()),
            0x5653544b
        );
        assert_eq!(
            u32::from_le_bytes(bytes[8..12].try_into().unwrap()) as usize,
            n
        );
        assert_eq!(f64::from_le_bytes(bytes[16..24].try_into().unwrap()), 8.);
        assert_eq!(f64::from_le_bytes(bytes[56..64].try_into().unwrap()), 1.25);
        assert!(f64::from_le_bytes(bytes[72..80].try_into().unwrap()).is_nan());
    }
}
