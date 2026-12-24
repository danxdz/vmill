const point=p=>Array.isArray(p)&&p.length===3&&p.every(Number.isFinite)?p:null;
const frameKey=(p,origin)=>JSON.stringify([p?.layout??'part_zxy',p?.origin??origin??null]);
export function aptPreview(report,{file=0,frame='',tool='',cursor=Infinity}={}){
 const events=report?.source_verified?report.files?.[file]?.events??[]:[];
 const frames=new Map(),segments=[],markers=[];let unresolved=0;
 const tools=[...new Set(events.map(e=>e.tool?.station).filter(v=>Number.isInteger(v)&&v>0))];
 for(let index=0;index<events.length;index++){
  const e=events[index],d=e.detail??{},to=point(d.to?.part_position),from=point(d.from?.part_position);
  const end=e.kind==='implicit_arc'?point(d.geometry?.endpoint_part_xyz):null;
  const key=frameKey(d.to??d.start,e.origin);
  if(to||end){if(!frames.has(key))frames.set(key,{key,label:`Frame ${frames.size+1} · ${d.to?.layout??d.start?.layout??'part_zxy'}`});}
  if(index>cursor||tool&&String(e.tool?.station)!==String(tool)||frame&&key!==frame)continue;
  if(e.kind==='position'&&to&&from&&frameKey(d.from,e.origin)===key)segments.push({from,to,mode:d.mode??'unspecified',index});
  if(to)markers.push({point:to,kind:e.kind,index});
  if(end)markers.push({point:end,kind:'implicit_arc',index});
  if(e.kind==='implicit_arc'||e.kind==='cycle_location'||['position','start_position'].includes(e.kind)&&!to)unresolved++;
 }
 return{frames:[...frames.values()],tools,events,segments,markers,unresolved};
}
