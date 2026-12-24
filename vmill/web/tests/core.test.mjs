import test from 'node:test';import assert from 'node:assert/strict';
import {createLathe,getPose,jog,axisWorldDirection,setAngle,setTurretTilt,indexTurret,setStationCount,setStationType,stationAngle,setMount,validate,parseNC} from '../core.mjs';
const near=(a,b,t=1e-6)=>assert.ok(Math.abs(a-b)<t,`${a} != ${b}`);
test('default machine is valid',()=>assert.deepEqual(validate(createLathe()),[]));
test('default bed 45 and turret face 90',()=>{let m=createLathe();assert.equal(m.bedAngle,45);assert.equal(m.turretTilt,90)});
test('lathe Z jog moves X world coordinate 10mm',()=>{let m=createLathe();let p=getPose(m,'saddle').p;jog(m,'Z',10);near(getPose(m,'saddle').p[0]-p[0],10)});
test('lathe X+20 diameter results physical 10mm along 45 degree slant',()=>{let m=createLathe(),p=getPose(m,'cross').p;jog(m,'X',20);let q=getPose(m,'cross').p;near(q[1]-p[1],10/Math.sqrt(2));near(q[2]-p[2],10/Math.sqrt(2))});
test('X axis world direction updates with bed rotation',()=>{let m=createLathe();let v=axisWorldDirection(m,'X');near(v[1],Math.SQRT1_2);near(v[2],Math.SQRT1_2);setAngle(m,30);v=axisWorldDirection(m,'X');near(v[1],Math.cos(Math.PI/6));near(v[2],.5)});
test('Z axis stays along spindle when slope changes',()=>{let m=createLathe();setAngle(m,60);assert.deepEqual(axisWorldDirection(m,'Z'),[1,0,0])});
test('turret indexing leaves X/Z axis untouched',()=>{let m=createLathe();jog(m,'X',20);jog(m,'Z',-30);indexTurret(m,4);assert.equal(m.axes.X.value,20);assert.equal(m.axes.Z.value,-30);assert.equal(m.turret.activeStation,4)});
test('turret indexing rotates 45 degrees per 8-station index',()=>{let m=createLathe();indexTurret(m,2);near(stationAngle(m),-45);near(m.turret.displayAngle,-45)});
test('12-station turret uses 30 degrees increments',()=>{let m=createLathe();setStationCount(m,12);indexTurret(m,3);near(stationAngle(m),-60)});
test('turret reduction rejects assigned stations',()=>{let m=createLathe();setStationCount(m,12);setStationType(m,12,'od');assert.throws(()=>setStationCount(m,8),/Clear assigned/);assert.equal(m.turret.stationCount,12)});
test('station visual placeholder assignments persist across indexing',()=>{let m=createLathe();setStationType(m,6,'drill');indexTurret(m,6);assert.equal(m.turret.stations[5].type,'drill')});
test('travel limit enforced for jog',()=>{let m=createLathe();assert.throws(()=>jog(m,'X',1e3),/travel limit/);assert.equal(m.axes.X.value,0)});
test('valid example parsing',()=>{let m=createLathe();let p=parseNC('%\nG21 G90\nG0 X60 Z80\nG1 Z10 F240\nM30\n%',m);assert.equal(p.moves.length,2);assert.deepEqual(p.moves[1].end,{X:60,Z:10});assert.equal(p.stopped,true)});
test('invalid G2 fails closed',()=>assert.throws(()=>parseNC('G2 X20 Z0',createLathe()),/unsupported G2/));
test('unsupported T-word fails closed',()=>assert.throws(()=>parseNC('T0101 G0 X0',createLathe()),/unsupported T/));
test('out-of-range NC moves fail closed',()=>assert.throws(()=>parseNC('G0 X300 Z0',createLathe()),/outside limits/));
test('G91 incremental movement',()=>{let p=parseNC('G91\nG1 X10\nG1 Z-10\nM30',createLathe());assert.equal(p.moves[1].end.X,10);assert.equal(p.moves[1].end.Z,-10)});
test('machine validation detects cyclic parent relationship',()=>{let m=createLathe();m.components.find(c=>c.id==='base').parent='turretDisk';assert.match(validate(m).join(' '),/cyclic/)});
test('turret tilt accepts 90 degrees and updates its local frame',()=>{
  const m=createLathe();setTurretTilt(m,90);
  assert.equal(m.turretTilt,90);
  assert.equal(m.components.find(c=>c.id==='turretFrame').rot[1],-90);
  assert.deepEqual(validate(m),[]);
  // Turret tilt is independent of the bed slope and NC axes.
  assert.equal(m.bedAngle,45);assert.equal(m.axes.X.value,0);assert.equal(m.axes.Z.value,0);
});
test('turret tilt boundaries are 0 to 180 degrees',()=>{
  const m=createLathe();setTurretTilt(m,0);setTurretTilt(m,180);
  assert.equal(m.turretTilt,180);
  assert.throws(()=>setTurretTilt(m,-1),/0…180/);
  assert.throws(()=>setTurretTilt(m,181),/0…180/);
  assert.throws(()=>setTurretTilt(m,NaN),/0…180/);
  assert.equal(m.turretTilt,180);
});
test('invalid bed angle rejected',()=>assert.throws(()=>setAngle(createLathe(),90),/20…65/));
test('first turret station mount is near spindle axis at home (geometry regression)',async()=>{const {pt}=await import('../core.mjs');let m=createLathe(),pose=getPose(m,'turretDisk'),a=-135*Math.PI/180;let q=pt(pose,[67*Math.cos(a),67*Math.sin(a),0]),sp=getPose(m,'spindle').p;assert.ok(Math.abs(q[1]-sp[1])<22,'lateral offset');assert.ok(Math.abs(q[2]-sp[2])<22,'height offset')});
test('turret support is behind disc and longitudinally to its left',()=>{let m=createLathe(),a=getPose(m,'turretBase').p,b=getPose(m,'turretDisk').p;assert.ok(a[0]<b[0] && a[1]>b[1],`support ${a} disk ${b}`)});

test('all machine components have local position and rotation',()=>{const m=createLathe();for(const c of m.components){assert.equal(c.pos.length,3);assert.equal(c.rot.length,3);}});
test('moving parent headstock moves attached chuck and stock without moving turret',()=>{
 const m=createLathe(),a=getPose(m,'chuck').p,b=getPose(m,'turretDisk').p;
 setMount(m,'headstock','pos',0,-250);const next=getPose(m,'chuck').p;
 near(next[0]-a[0],17);assert.deepEqual(getPose(m,'turretDisk').p,b);
});
test('moving turret support drags turret face and stations but not spindle',()=>{
 const m=createLathe(),p=getPose(m,'turretDisk').p,sp=getPose(m,'spindle').p;
 setMount(m,'turretBase','pos',0,-40);near(getPose(m,'turretDisk').p[0]-p[0],20);
 assert.deepEqual(getPose(m,'spindle').p,sp);
});
test('rotation edit updates all descendants while preserving joint state',()=>{
 const m=createLathe(),p=getPose(m,'turretDisk').p;
 setMount(m,'turretBase','rot',2,30);
 assert.ok(Math.hypot(...getPose(m,'turretDisk').p.map((v,i)=>v-p[i]))>5);
 assert.equal(m.axes.X.value,0);assert.equal(m.axes.Z.value,0);
});
test('turret inclination and mount rotation remain synchronized',()=>{
 const m=createLathe();setMount(m,'turretFrame','rot',1,-65);
 assert.equal(m.turretTilt,65);assert.deepEqual(validate(m),[]);
});
test('slant and saddle rotations are constrained to bed angle editor',()=>{
 const m=createLathe();assert.throws(()=>setMount(m,'slant','rot',0,90),/bed inclination/);
 assert.throws(()=>setMount(m,'saddle','rot',0,90),/bed inclination/);
});
test('invalid mount values reject without corrupting config',()=>{
 const m=createLathe(),p=[...m.components.find(c=>c.id==='chuck').pos];
 assert.throws(()=>setMount(m,'chuck','pos',0,Infinity));
 assert.throws(()=>setMount(m,'chuck','pos',0,100001));
 assert.deepEqual(m.components.find(c=>c.id==='chuck').pos,p);
});
test('saved machine roundtrip preserves geometry transforms and index',()=>{
 let m=createLathe();setMount(m,'turretBase','pos',1,63);setMount(m,'headstock','pos',2,173);
 indexTurret(m,4);m=JSON.parse(JSON.stringify(m));assert.deepEqual(validate(m),[]);
 assert.equal(m.components.find(c=>c.id==='turretBase').pos[1],63);assert.equal(m.turret.activeStation,4);
});
test('default active station reference near spindle centerline and support behind turret',async()=>{
 const {pt}=await import('../core.mjs');const m=createLathe(),a=-135*Math.PI/180;
 const q=pt(getPose(m,'turretDisk'),[67*Math.cos(a),67*Math.sin(a),0]);const s=getPose(m,'spindle').p;
 assert.ok(Math.hypot(q[1]-s[1],q[2]-s[2])<3,`radial offset ${(q[1]-s[1]).toFixed(1)}, ${(q[2]-s[2]).toFixed(1)}`);
 assert.ok(getPose(m,'turretBase').p[0]<getPose(m,'turretDisk').p[0]);
});
