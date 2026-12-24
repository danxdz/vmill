const normalize=p=>p.replaceAll('\\','/').replace(/^\.\//,'');
const basename=p=>normalize(p).split('/').at(-1);
export const isBackupProgram=p=>/\.(mpf|spf|nc|job)$/i.test(p);

// Keep the inventory intact. Flatten only the selected workpiece's execution scope.
export function backupProgramFiles(files,selected){
 const entries=Object.entries(files).map(([path,text])=>[normalize(path),text]);
 const source=selected?normalize(selected):'';
 if(source&&!entries.some(([path])=>path===source))throw Error('Selected backup program is missing.');
 const parts=source.split('/'),wp=parts.findIndex(p=>/\.wpd$/i.test(p));
 const directory=wp>=0?parts.slice(0,wp+1).join('/') : parts.slice(0,-1).join('/');
 const local=path=>directory?path.startsWith(directory+'/'):!path.includes('/');
 const out=Object.create(null),origins=new Map();
 const priority=path=>local(path)?100:path.split('/').some(p=>/^CUS\.DIR$/i.test(p))?30:path.split('/').some(p=>/^CMA\.DIR$/i.test(p))?20:path.split('/').some(p=>/^CST\.DIR$/i.test(p))?10:0;
 function add(path,text,rank){
  const key=basename(path).toUpperCase(),old=origins.get(key);
  if(old){
   if(old.rank>rank)return;
   if(rank>old.rank){out[key]=text;origins.set(key,{path,rank});return;}
   if(out[key]!==text)throw Error(`Ambiguous backup program ${key}: ${old.path} and ${path}. Select a workpiece or a narrower backup folder.`);
   return;
  }
  out[key]=text;origins.set(key,{path,rank});
 }
 for(const [path,text] of entries.sort((a,b)=>source?priority(b[0])-priority(a[0]):0)){
  if(!isBackupProgram(path))continue;
  if(source){
   if(local(path))add(path,text,100);
   // Common readable cycles may be shared; never borrow another workpiece's code.
   else if(/\.spf$/i.test(path)&&!path.split('/').some(p=>/\.wpd$/i.test(p)))add(path,text,priority(path));
  }else add(path,text,0);
 }
 return out;
}

export async function readBackupFiles(list){
 let total=0,skipped=0;const files=Object.create(null),seen=new Set();
 for(const file of Array.from(list)){
  if(!/\.(mpf|spf|nc|job|txt|ini|tea|sea)$/i.test(file.name)){skipped++;continue;}
  total+=file.size;
  if(total>10_000_000||seen.size>=1000)throw Error('Backup text exceeds 10 MB / 1000 files');
  const path=normalize(file.webkitRelativePath||file.name),key=path.toUpperCase();
  if(seen.has(key))throw Error('Duplicate backup path: '+path);
  seen.add(key);
  const text=await file.text();
  if(text.includes('\0')){skipped++;continue;}
  files[path]=text.replace(/^\uFEFF/,'');
 }
 return {files,skipped};
}
