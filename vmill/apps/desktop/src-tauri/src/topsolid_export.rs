//! Portable process boundary to the shared Tools Manager extraction code.
use std::{path::{Path,PathBuf},process::{Command,Stdio},io::{BufRead,BufReader,Read,Write},sync::{Arc,Mutex}};
fn manager_folder(path:PathBuf)->Option<PathBuf>{
 if path.join("Export-VMillCAM.ps1").is_file(){Some(path)}else{let nested=path.join("TopSolid_Tools_Manager");nested.join("Export-VMillCAM.ps1").is_file().then_some(nested)}
}
fn manager()->Result<PathBuf,String>{manager_for(&std::env::current_exe().map_err(|e|e.to_string())?)}
/// The one Tools Manager lookup: exporter and CAD runtime must use the same folder.
pub(super) fn manager_for(exe:&Path)->Result<PathBuf,String>{
 if let Some(path)=std::env::var_os("VMILL_TOOLS_MANAGER"){return manager_folder(PathBuf::from(path)).ok_or("VMILL_TOOLS_MANAGER has no Export-VMillCAM.ps1".into());}
 for root in exe.ancestors(){let config=root.join("topsolid-import.json");if config.is_file(){
  let value:serde_json::Value=serde_json::from_slice(&std::fs::read(&config).map_err(|e|e.to_string())?).map_err(|e|format!("TopSolid import configuration: {e}"))?;
  let path=value["tools_manager"].as_str().ok_or("tools_manager is missing from topsolid-import.json")?;
  return manager_folder(root.join(path)).ok_or_else(||format!("Configured Tools Manager exporter is missing: {}",root.join(path).display()));
 }}
 let mut candidates=Vec::new();for parent in exe.ancestors(){if let Ok(entries)=std::fs::read_dir(parent){for entry in entries.flatten(){if entry.file_name().to_string_lossy().starts_with("TopSolid_Tools_Manager"){if let Some(path)=manager_folder(entry.path()){candidates.push(path);}}}}}
 candidates.sort();candidates.dedup();match candidates.len(){1=>Ok(candidates.remove(0)),0=>Err("Shared Tools Manager exporter not found. Configure topsolid-import.json or VMILL_TOOLS_MANAGER.".into()),_=>Err("Multiple Tools Manager installations found. Select one in topsolid-import.json.".into())}
}
fn import_root()->Result<PathBuf,String>{
 let exe=std::env::current_exe().map_err(|e|e.to_string())?;
 let root=exe.ancestors().find(|p|p.join("apps/desktop/src-tauri").is_dir()).unwrap_or_else(||exe.parent().unwrap());
 Ok(root.join("imports"))
}
pub(super) fn import_log()->Result<String,String>{
 let path=import_root()?.join("TopSolid-import.log");
 if !path.is_file(){return Ok("No TopSolid import log yet.".into());}
 let mut file=std::fs::File::open(&path).map_err(|e|e.to_string())?;
 let size=file.metadata().map_err(|e|e.to_string())?.len();
 if size>200_000{use std::io::{Seek,SeekFrom};file.seek(SeekFrom::End(-200_000)).map_err(|e|e.to_string())?;}
 let mut bytes=Vec::new();file.read_to_end(&mut bytes).map_err(|e|e.to_string())?;
 Ok(format!("{}\n{}",path.display(),String::from_utf8_lossy(&bytes)))
}
fn pump<R:Read>(reader:R,log:Arc<Mutex<std::fs::File>>,progress:Arc<dyn Fn(&str)+Send+Sync>)->Result<Option<String>,String>{
 let mut reader=BufReader::new(reader);let mut bytes=Vec::new();let mut package=None;
 loop{bytes.clear();let count=reader.read_until(b'\n',&mut bytes).map_err(|e|e.to_string())?;if count==0{break;}
  let line=String::from_utf8_lossy(&bytes);let line=line.trim_end_matches(['\r','\n']);
  if let Some(path)=line.strip_prefix("VMILL_PACKAGE="){package=Some(path.to_string());}
  {let mut file=log.lock().map_err(|e|e.to_string())?;writeln!(file,"{line}").map_err(|e|e.to_string())?;file.flush().map_err(|e|e.to_string())?;}
  progress(line);
 }Ok(package)
}
fn package_path(path:&str,destination:&Path)->Result<PathBuf,String>{
 let path=std::fs::canonicalize(path.trim()).map_err(|e|e.to_string())?;
 let target=std::fs::canonicalize(destination).map_err(|e|e.to_string())?;
 if !path.starts_with(target)||path.file_name().and_then(|v|v.to_str())!=Some("VMill-CAM.json"){return Err("Invalid exporter output path".into());}
 Ok(path)
}
pub(super) fn export_current(expected_cam:Option<&str>,progress:impl Fn(&str)+Send+Sync+'static)->Result<String,String>{
 if !cfg!(windows){return Err("Live TopSolid export requires Windows".into());}
 let destination=import_root()?;std::fs::create_dir_all(&destination).map_err(|e|e.to_string())?;
 let log_path=destination.join("TopSolid-import.log");
 let mut file=std::fs::File::create(&log_path).map_err(|e|e.to_string())?;
 let exporter=match manager(){Ok(v)=>v,Err(e)=>{writeln!(file,"Configuration: {e}").map_err(|e|e.to_string())?;return Err(format!("{e}\nLog: {}",log_path.display()));}};
 writeln!(file,"Tools Manager: {}\nDestination: {}\n",exporter.display(),destination.display()).map_err(|e|e.to_string())?;
 let log=Arc::new(Mutex::new(file));let progress:Arc<dyn Fn(&str)+Send+Sync>=Arc::new(progress);
 progress("Starting TopSolid exporter…");
 let shell=PathBuf::from(std::env::var_os("SystemRoot").ok_or("Windows directory unavailable")?).join("System32/WindowsPowerShell/v1.0/powershell.exe");
 let mut command=Command::new(shell);
 command.args(["-NoProfile","-NonInteractive","-ExecutionPolicy","Bypass","-File"]).arg(exporter.join("Export-VMillCAM.ps1")).arg("-Destination").arg(&destination).current_dir(&exporter).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::piped());
 if let Some(id)=expected_cam{command.arg("-ExpectedCamId").arg(id);}
 #[cfg(windows)] {use std::os::windows::process::CommandExt;command.creation_flags(0x08000000);}
 let mut child=command.spawn().map_err(|e|format!("Cannot launch TopSolid exporter: {e}\nLog: {}",log_path.display()))?;
 let out=child.stdout.take().ok_or("Exporter stdout unavailable")?;let err=child.stderr.take().ok_or("Exporter stderr unavailable")?;
 let output={let log=log.clone();let progress=progress.clone();std::thread::spawn(move||pump(out,log,progress))};
 let errors={let log=log.clone();let progress=progress.clone();std::thread::spawn(move||pump(err,log,progress))};
 let status=child.wait().map_err(|e|e.to_string())?;
 let package=output.join().map_err(|_|"Exporter output reader failed")??;
 errors.join().map_err(|_|"Exporter error reader failed")??;
 writeln!(log.lock().map_err(|e|e.to_string())?,"Exit: {status}").map_err(|e|e.to_string())?;
 if !status.success(){return Err(format!("TopSolid export failed ({status}). Expand the import output for details.\nLog: {}",log_path.display()));}
 let path=package_path(&package.ok_or("Exporter did not return a CAM package")?,&destination)?;
 if std::fs::metadata(&path).map_err(|e|e.to_string())?.len()>180_000_000{return Err("Exported CAM package exceeds 180 MB".into());}
 progress("Reading exported CAM package…");std::fs::read_to_string(path).map_err(|e|e.to_string())
}

#[cfg(test)]mod tests{
 use super::*;
 #[test]fn stream_writes_utf8_errors_and_finds_package(){
  let path=PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(format!("vmill-import-stream-{}.log",std::process::id()));
  let file=Arc::new(Mutex::new(std::fs::File::create(&path).unwrap()));
  let lines=Arc::new(Mutex::new(Vec::new()));let events=lines.clone();
  let marker=pump(std::io::Cursor::new("Préparation\r\nErreur CAM\nVMILL_PACKAGE=C:/test/VMill-CAM.json\n".as_bytes()),file.clone(),Arc::new(move|line|events.lock().unwrap().push(line.to_string()))).unwrap();
  assert_eq!(marker.as_deref(),Some("C:/test/VMill-CAM.json"));assert_eq!(lines.lock().unwrap().len(),3);
  assert!(std::fs::read_to_string(&path).unwrap().contains("Préparation\nErreur CAM"));drop(file);std::fs::remove_file(path).unwrap();
 }
}
