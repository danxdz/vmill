// VMill lathe v0.5: simulation-only machine model; mm, degrees. World X=spindle direction,
// world Y=machine rear, world Z=up. Program Z runs along world X; program X is diameter.
export const add=(a,b)=>a.map((x,i)=>x+b[i]);
export const sub=(a,b)=>a.map((x,i)=>x-b[i]);
export const mul=(a,s)=>a.map(x=>x*s);
export const dot=(a,b)=>a.reduce((t,x,i)=>t+x*b[i],0);
export const length=a=>Math.hypot(...a);
export const norm=a=>{const d=length(a); if(d<1e-9)throw Error('Zero axis');return mul(a,1/d)};
export const ident=()=>[[1,0,0],[0,1,0],[0,0,1]];
export const matMul=(a,b)=>a.map(row=>b[0].map((_,j)=>row.reduce((t,x,k)=>t+x*b[k][j],0)));
export const matVec=(m,v)=>m.map(row=>dot(row,v));
export const rotAxis=(a,degrees)=>{const [x,y,z]=norm(a),c=Math.cos(degrees*Math.PI/180),s=Math.sin(degrees*Math.PI/180),t=1-c;return [[t*x*x+c,t*x*y-s*z,t*x*z+s*y],[t*x*y+s*z,t*y*y+c,t*y*z-s*x],[t*x*z-s*y,t*y*z+s*x,t*z*z+c]]};
export const rotEuler=e=>matMul(rotAxis([0,0,1],e[2]),matMul(rotAxis([0,1,0],e[1]),rotAxis([1,0,0],e[0])));
export const pose=(p=[0,0,0],r=ident())=>({p,r});
export const compose=(a,b)=>({p:add(a.p,matVec(a.r,b.p)),r:matMul(a.r,b.r)});
export const pt=(a,p)=>add(a.p,matVec(a.r,p));
export const clamp=(v,a,b)=>Math.max(a,Math.min(b,v));

const comp=(id,name,parent,pos,rot,geom,color,extra={})=>({id,name,parent,pos,rot,geom,color,...extra});
export function createLathe(){
 const deg=45,dir=[0,Math.cos(deg*Math.PI/180),Math.sin(deg*Math.PI/180)];
 const machine={name:'VMill Slant-Bed Lathe (concept)',version:6,units:'mm',bedAngle:45,turretTilt:90,
 axes:{Z:{min:-170,max:160,value:0,home:0,scale:1,axis:[1,0,0]},X:{min:-120,max:180,value:0,home:0,scale:.5,axis:dir}},
 turret:{stationCount:8,activeStation:1,displayAngle:0,stations:Array.from({length:8},(_,i)=>({number:i+1,type:i===0?'od':i===1?'drill':'empty'}))},
 objectOffsets:{},components:[
 comp('base','Lathe base',null,[0,0,20],[0,0,0],{type:'box',size:[760,380,56]},'#263746'),
 comp('footL','Left foot','base',[-260,0,-32],[0,0,0],{type:'box',size:[145,285,50]},'#314554',{decorative:true}),
 comp('footR','Right foot','base',[240,0,-32],[0,0,0],{type:'box',size:[145,285,50]},'#314554',{decorative:true}),
 comp('slant','45° slant bed','base',[0,0,71],[45,0,0],{type:'box',size:[675,250,26]},'#365366',{group:'bed'}),
 comp('rail1','Lower guideway','slant',[0,-85,19],[0,0,0],{type:'box',size:[605,14,7]},'#9bb0b8',{decorative:true}),
 comp('rail2','Upper guideway','slant',[0,85,19],[0,0,0],{type:'box',size:[605,14,7]},'#9bb0b8',{decorative:true}),
 comp('railL','Guide strip L','slant',[0,-85,23],[0,0,0],{type:'box',size:[605,3,2]},'#d7e1e3',{decorative:true}),
 comp('railR','Guide strip R','slant',[0,85,23],[0,0,0],{type:'box',size:[605,3,2]},'#d7e1e3',{decorative:true}),
 comp('headstock','Headstock','base',[-267,-80,162],[0,0,0],{type:'box',size:[160,157,180]},'#49677a',{group:'headstock'}),
 comp('headtop','Headstock top','headstock',[-5,0,88],[0,0,0],{type:'box',size:[155,158,9]},'#658295',{decorative:true}),
 comp('spindle','Main spindle','headstock',[96,0,0],[0,90,0],{type:'cylinder',radius:57,length:46,segments:48},'#718b9a',{group:'spindle'}),
 comp('spindleNose','Spindle nose','spindle',[0,0,30],[0,0,0],{type:'cylinder',radius:49,length:17,segments:48},'#a6b7c0',{decorative:true}),
 comp('chuck','Chuck','spindle',[0,0,46],[0,0,0],{type:'cylinder',radius:61,length:35,segments:48},'#567e85',{group:'spindle'}),
 comp('chuckFace','Chuck face','chuck',[0,0,19],[0,0,0],{type:'cylinder',radius:48,length:3,segments:48},'#9baeb4',{decorative:true}),
 comp('jaw1','Chuck jaw 1','chuck',[34,0,23],[0,0,0],{type:'box',size:[22,30,22]},'#b8c4c7',{decorative:true}),
 comp('jaw2','Chuck jaw 2','chuck',[-17,29.45,23],[0,0,120],{type:'box',size:[22,30,22]},'#b8c4c7',{decorative:true}),
 comp('jaw3','Chuck jaw 3','chuck',[-17,-29.45,23],[0,0,-120],{type:'box',size:[22,30,22]},'#b8c4c7',{decorative:true}),
 comp('stock','Sample stock (concept)','chuck',[0,0,81],[0,0,0],{type:'cylinder',radius:23,length:98,segments:40},'#a5b7c6',{group:'stock'}),
 comp('saddle','Z saddle','base',[120,50,101],[45,0,0],{type:'box',size:[152,142,36]},'#426780',{group:'Z'}),
 comp('saddleCap','Z saddle guides','saddle',[0,0,22],[0,0,0],{type:'box',size:[140,132,11]},'#6687a0',{decorative:true}),
 comp('cross','X cross-slide','saddle',[0,0,45],[0,0,0],{type:'box',size:[116,104,44]},'#5d7890',{group:'X'}),
 comp('crossCap','X slide top','cross',[0,0,26],[0,0,0],{type:'box',size:[106,101,10]},'#8aa5b6',{decorative:true}),
 comp('turretBase','Rear turret support','cross',[-60,42.5,67.4],[0,0,0],{type:'box',size:[102,89,65]},'#49657a',{group:'turret'}),
 comp('turretArm','Turret mounting bracket','turretBase',[52,-26,30],[0,0,0],{type:'box',size:[112,70,35]},'#6e8aa0',{decorative:true}),
 comp('turretFrame','Turret face mount','turretBase',[104,-44,70],[0,-90,0],{type:'box',size:[55,55,18]},'#3b5368',{group:'turret'}),
 comp('turretHousing','Turret bearing','turretFrame',[0,0,5],[0,0,0],{type:'cylinder',radius:42,length:29,segments:48},'#587487',{decorative:true}),
 comp('turretDisk','Indexed turret','turretFrame',[0,0,30],[0,0,0],{type:'cylinder',radius:68,length:42,segments:8},'#6c8798',{group:'turret'}),
 comp('turretRing','Turret ring','turretDisk',[0,0,22],[0,0,0],{type:'cylinder',radius:41,length:2,segments:48},'#677e8c',{decorative:true}),
 comp('turretHub','Turret hub','turretDisk',[0,0,25],[0,0,0],{type:'cylinder',radius:14,length:7,segments:24},'#e1c49a',{decorative:true})
 ]};
 return machine;
}
export function getComponent(machine,id){return machine.components.find(c=>c.id===id)};

// Machine setup moves are separate from NC jogging. Positions are in the parent's local frame.
// Reject illegal edits before mutating, so a bad value cannot corrupt the saved configuration.
export function setMount(machine,id,kind,index,value){
 const c=getComponent(machine,id);
 if(!c)throw Error('Unknown component '+id);
 if(!['pos','rot'].includes(kind)||![0,1,2].includes(index)||!Number.isFinite(value))throw Error('Invalid mount edit');
 if(Math.abs(value)>100000)throw Error('Mount value outside editor safety bounds');
 if(kind==='rot' && (id==='slant'||id==='saddle'))throw Error('Use bed inclination to rotate X-slide and slant bed together');
 if(id==='turretFrame' && kind==='rot' && index===1){setTurretTilt(machine,-value);return;}
 c[kind][index]=+value.toFixed(4);
}

export function getPose(machine,id,cache=new Map()){if(cache.has(id))return cache.get(id);const c=getComponent(machine,id);if(!c)throw Error('Unknown component '+id);let parent=c.parent?getPose(machine,c.parent,cache):pose();const local=pose(add(c.pos,machine.objectOffsets[c.id]||[0,0,0]),rotEuler(c.rot));let w=compose(parent,local);
 if(c.id==='saddle')w=compose(w,pose(mul(machine.axes.Z.axis,machine.axes.Z.value*machine.axes.Z.scale)));
 if(c.id==='cross')w=compose(w,pose([0,machine.axes.X.value*machine.axes.X.scale,0])); // Local Y lies in the bed's 45° plane.
 if(c.id==='turretDisk')w=compose(w,pose([0,0,0],rotAxis([0,0,1],machine.turret.displayAngle)));
 cache.set(id,w);return w;}
export function axisWorldDirection(machine,letter){const a=machine.axes[letter];if(!a)throw Error('Unknown axis');if(letter==='Z')return [1,0,0];const saddle=getPose(machine,'saddle');return matVec(saddle.r,[0,1,0]);}
export function jog(machine,letter,delta){const a=machine.axes[letter];if(!a)throw Error('Unknown NC axis '+letter);if(!Number.isFinite(delta))throw Error('Invalid jog');const next=+(a.value+delta).toFixed(6);if(next<a.min||next>a.max)throw Error(`${letter}: travel limit ${a.min}…${a.max} mm`);a.value=next;return next;}
export function setAngle(machine,angle){if(!Number.isFinite(angle)||angle<20||angle>65)throw Error('Bed angle must be 20…65°');machine.bedAngle=angle;for(const c of machine.components){if(['slant','saddle'].includes(c.id))c.rot[0]=angle;}const dir=[0,Math.cos(angle*Math.PI/180),Math.sin(angle*Math.PI/180)];machine.axes.X.axis=dir;return dir;}
export function setTurretTilt(machine,angle){if(!Number.isFinite(angle)||angle<0||angle>180)throw Error('Turret tilt must be 0…180°');machine.turretTilt=angle;getComponent(machine,'turretFrame').rot[1]=-angle;}
export function setStationCount(machine,count){if(![6,8,10,12].includes(count))throw Error('Station count must be 6, 8, 10 or 12');const old=machine.turret.stations;if(old.slice(count).some(s=>s.type!=='empty'))throw Error('Clear assigned stations before reducing count');machine.turret.stationCount=count;machine.turret.stations=Array.from({length:count},(_,i)=>old[i]||{number:i+1,type:'empty'});machine.turret.activeStation=Math.min(machine.turret.activeStation,count);machine.turret.displayAngle=stationAngle(machine);}
export function stationAngle(machine){return -360*(machine.turret.activeStation-1)/machine.turret.stationCount;}
export function indexTurret(machine,n){if(!Number.isInteger(n)||n<1||n>machine.turret.stationCount)throw Error('Invalid station');machine.turret.activeStation=n;machine.turret.displayAngle=stationAngle(machine);}
export function setStationType(machine,n,type){if(!['empty','od','id','groove','drill'].includes(type))throw Error('Invalid station type');if(!Number.isInteger(n)||n<1||n>machine.turret.stationCount)throw Error('Invalid station');machine.turret.stations[n-1].type=type;}
export function validate(machine){let err=[];if(!machine||!Array.isArray(machine.components))return ['Machine missing'];const ids=new Set();for(const c of machine.components){if(ids.has(c.id))err.push('Duplicate id: '+c.id);ids.add(c.id);if(!Array.isArray(c.pos)||!Array.isArray(c.rot)||c.pos.length!==3||c.rot.length!==3||!c.pos.every(Number.isFinite)||!c.rot.every(Number.isFinite))err.push(c.id+': invalid pose');if(c.geom?.type==='mesh'&&!c.geom.meshKey)err.push(c.id+': invalid mesh key');}for(const c of machine.components){if(c.parent&&!ids.has(c.parent))err.push(c.id+': missing parent');let p=c.parent,seen=new Set([c.id]);while(p){if(seen.has(p)){err.push(c.id+': cyclic parent');break;}seen.add(p);p=getComponent(machine,p)?.parent;}}for(const [letter,a] of Object.entries(machine.axes||{})){if(![a.min,a.max,a.value,a.scale].every(Number.isFinite)||a.min>a.max||a.value<a.min||a.value>a.max)err.push(letter+': invalid travel');}if(!Number.isFinite(machine.turretTilt)||machine.turretTilt<0||machine.turretTilt>180||getComponent(machine,'turretFrame')?.rot[1]!==-machine.turretTilt)err.push('Turret tilt transform mismatch');if(![6,8,10,12].includes(machine.turret?.stationCount)||machine.turret.stations.length!==machine.turret.stationCount)err.push('Turret count mismatch');return [...new Set(err)];}
export function parseNC(program,machine){let absolute=true,scale=1,mode='G0',feed=200,seenStop=false;const state={X:machine.axes.X.home,Z:machine.axes.Z.home},out=[];const lines=program.split(/\r?\n/);for(let i=0;i<lines.length;i++){
 const t=lines[i].replace(/\([^)]*\)/g,'').replace(/;.*$/,'').trim().toUpperCase();if(!t||t==='%'||/^O\d+$/.test(t))continue;
 const tokens=[...t.matchAll(/([A-Z])\s*([-+]?(?:\d+\.?\d*|\.\d+))/g)];if(t.replace(/([A-Z])\s*([-+]?(?:\d+\.?\d*|\.\d+))/g,'').replace(/\s+/g,''))throw Error(`Line ${i+1}: unsupported syntax`);
 let next={...state},stop=false;for(const [,letter,s]of tokens){const v=Number(s);if(letter==='N')continue;if(letter==='G'){if(v===0||v===1)mode='G'+v;else if(v===90)absolute=true;else if(v===91)absolute=false;else if(v===20)scale=25.4;else if(v===21)scale=1;else throw Error(`Line ${i+1}: unsupported G${v}`);}else if(letter==='X'||letter==='Z'){next[letter]=absolute?v*scale:state[letter]+v*scale;}else if(letter==='F'){if(v<=0)throw Error(`Line ${i+1}: invalid feed`);feed=v*scale;}else if(letter==='M'){if(v!==2&&v!==30)throw Error(`Line ${i+1}: unsupported M${v}`);stop=true;}else throw Error(`Line ${i+1}: unsupported ${letter}`);}
 if(next.X!==state.X||next.Z!==state.Z){for(const axis of ['X','Z']){const a=machine.axes[axis];if(next[axis]<a.min||next[axis]>a.max)throw Error(`Line ${i+1}: ${axis} outside limits`);}out.push({start:{...state},end:{...next},mode,feed,line:i+1});state.X=next.X;state.Z=next.Z;}if(stop){seenStop=true;break;}}
 return {initial:{X:machine.axes.X.home,Z:machine.axes.Z.home},moves:out,stopped:seenStop};}
