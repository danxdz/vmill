import {getPose,compose,pose,rotEuler,pt,norm,sub,add,mul} from './core.mjs';
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];
const dotted=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2];
const rgb=hex=>[1,3,5].map(i=>parseInt(hex.slice(i,i+2),16)/255);
const geomCache=new Map();
function facesMesh(vertices,triangles){const verts=[],normals=[],lines=[];for(const [a,b,c]of triangles){const p=vertices[a],q=vertices[b],r=vertices[c];if(!p||!q||!r)continue;const n=cross(sub(q,p),sub(r,p));let d=Math.hypot(...n)||1;const unit=n.map(x=>x/d);for(const v of [p,q,r]){verts.push(...v);normals.push(...unit);}}
return {vertices:new Float32Array(verts),normals:new Float32Array(normals)};}
function box(s){const [x,y,z]=s.map(v=>v/2),v=[[-x,-y,-z],[x,-y,-z],[x,y,-z],[-x,y,-z],[-x,-y,z],[x,-y,z],[x,y,z],[-x,y,z]];const f=[[0,2,1],[0,3,2],[4,5,6],[4,6,7],[0,1,5],[0,5,4],[1,2,6],[1,6,5],[2,3,7],[2,7,6],[3,0,4],[3,4,7]];return facesMesh(v,f);}
function cylinder(rad,len,segs=32){const verts=[],faces=[];for(const z of [-len/2,len/2]){for(let i=0;i<segs;i++){let a=2*Math.PI*i/segs;verts.push([rad*Math.cos(a),rad*Math.sin(a),z]);}}verts.push([0,0,-len/2],[0,0,len/2]);for(let i=0;i<segs;i++){const j=(i+1)%segs;faces.push([i,j,segs+i],[j,segs+j,segs+i]);faces.push([segs*2,j,i],[segs*2+1,segs+i,segs+j]);}return facesMesh(verts,faces);}
function wedge(s){const[x,y,z]=s.map(n=>n/2),v=[[-x,-y,-z],[x,-y,-z],[x,y,-z],[-x,y,-z],[-x,-y,z*.2],[x,-y,z*.2],[x,y,z*1.6],[-x,y,z*1.6]];return facesMesh(v,[[0,2,1],[0,3,2],[4,5,6],[4,6,7],[0,1,5],[0,5,4],[1,2,6],[1,6,5],[2,3,7],[2,7,6],[3,0,4],[3,4,7]]);}
function getGeom(g,meshes){const key=g.type+JSON.stringify(g);if(g.type==='mesh'){const m=meshes[g.meshKey];if(!m)throw Error("Missing mesh "+g.meshKey);return facesMesh(m.vertices,m.triangles);}if(geomCache.has(key))return geomCache.get(key);const m=g.type==='box'?box(g.size):g.type==='cylinder'?cylinder(g.radius,g.length,g.segments||32):g.type==='wedge'?wedge(g.size):box([20,20,20]);geomCache.set(key,m);return m;}
const vertexShader=`#version 300 es
precision highp float;
layout(location=0) in vec3 aPosition;
layout(location=1) in vec3 aNormal;
uniform mat4 uMVP;
uniform mat4 uModel;
out vec3 vNormal;
out vec3 vWorld;
void main(){vec4 w=uModel*vec4(aPosition,1.0);vWorld=w.xyz;vNormal=mat3(uModel)*aNormal;gl_Position=uMVP*vec4(aPosition,1.0);}`;
const fragShader=`#version 300 es
precision highp float;
in vec3 vNormal;in vec3 vWorld;
uniform vec3 uColor;uniform int uFlat;
out vec4 color;
void main(){if(uFlat==1){color=vec4(uColor,1.0);return;}vec3 n=normalize(vNormal);vec3 light=normalize(vec3(-.37,-.55,1.0));float sun=.54*abs(dot(n,light));float fill=.15*max(0.0,dot(n,normalize(vec3(.22,.7,.7))));float ambient=.34;vec3 c=uColor*(ambient+sun+fill);c+=vec3(.05,.075,.09)*pow(max(dot(n,light),0.0),20.0);color=vec4(c,1.0);}`;
const lineVS=`#version 300 es
precision highp float;
layout(location=0) in vec3 aPosition;
uniform mat4 uVP;
void main(){gl_Position=uVP*vec4(aPosition,1.0);}`;
const lineFS=`#version 300 es
precision highp float;
uniform vec3 uColor;
out vec4 color;
void main(){color=vec4(uColor,1.0);}`;
function shader(gl,type,src){const o=gl.createShader(type);gl.shaderSource(o,src);gl.compileShader(o);if(!gl.getShaderParameter(o,gl.COMPILE_STATUS))throw Error(gl.getShaderInfoLog(o));return o;}
function makeGLProgram(gl,a,b){const p=gl.createProgram();gl.attachShader(p,shader(gl,gl.VERTEX_SHADER,a));gl.attachShader(p,shader(gl,gl.FRAGMENT_SHADER,b));gl.linkProgram(p);if(!gl.getProgramParameter(p,gl.LINK_STATUS))throw Error(gl.getProgramInfoLog(p));return p;}
function modelMatrix(p){const m=p.r,t=p.p;return new Float32Array([m[0][0],m[1][0],m[2][0],0,m[0][1],m[1][1],m[2][1],0,m[0][2],m[1][2],m[2][2],0,t[0],t[1],t[2],1]);}
function multiply4(a,b){const c=new Float32Array(16);for(let i=0;i<4;i++)for(let j=0;j<4;j++)for(let k=0;k<4;k++)c[i+j*4]+=a[i+k*4]*b[k+j*4];return c;}
function perspective(fov,aspect,near,far){const f=1/Math.tan(fov/2),q=1/(near-far);return new Float32Array([f/aspect,0,0,0,0,f,0,0,0,0,(far+near)*q,-1,0,0,2*far*near*q,0]);}
function view(eye,target){const f=norm(sub(target,eye)),right=norm(cross(f,[0,0,1])),up=cross(right,f);return new Float32Array([right[0],up[0],-f[0],0,right[1],up[1],-f[1],0,right[2],up[2],-f[2],0,-dotted(right,eye),-dotted(up,eye),dotted(f,eye),1]);}
const gridLines=(()=>{let v=[];for(let i=-10;i<=10;i++){v.push(-450,i*45,-33,450,i*45,-33,i*45,-460,-33,i*45,460,-33);}return new Float32Array(v)})();
const accent='#2cc8c3',lightAccent='#fbcf7a';
function positionStation(turret,number){const n=turret.stationCount,angle=(-135+(number-1)*360/n)*Math.PI/180,rad=60;return [Math.cos(angle)*rad,Math.sin(angle)*rad,24];}
function instances(machine,meshes,selected){const out=[];for(const c of machine.components){if(c.id==='stock'&&machine.showStock===false)continue;const geom=c.id==='stock'&&machine.useRealStep&&meshes.stock?{type:'mesh',meshKey:'stock'}:c.id==='turretDisk'?{...c.geom,segments:machine.turret.stationCount}:c.geom;if(geom?.type==='mesh'&&!meshes[geom.meshKey])geom={type:'box',size:[45,45,45]};const p=getPose(machine,c.id);out.push({id:c.id,geom,pose:p,color:c.color,selected:selected===c.id});}
 const disk=getPose(machine,'turretDisk');for(let i=1;i<=machine.turret.stationCount;i++){
  const st=machine.turret.stations[i-1];const radius=positionStation(machine.turret,i);const w=compose(disk,pose(radius,rotEuler([0,0,(-135+(i-1)*360/machine.turret.stationCount)])));
  out.push({id:'station'+i,geom:{type:'box',size:[27,22,17]},pose:w,color:i===machine.turret.activeStation?'#e8c07b':'#627987',selected:selected==='station'+i});
  if(st.type!=='empty'){
    const bar=compose(w,pose([0,0,16]));const sizes={od:[12,12,34],drill:[10,10,34],id:[14,14,31],groove:[17,9,31]};out.push({id:'station'+i,geom:{type:'box',size:sizes[st.type]||sizes.od},pose:bar,color:i===machine.turret.activeStation?'#f4d39b':'#b0bec6',selected:false});
  }
 }
 return out;}
export class LatheRenderer{
 constructor(canvas){this.canvas=canvas;this.gl=canvas.getContext('webgl2',{antialias:true,alpha:false,depth:true,preserveDrawingBuffer:true});if(!this.gl)throw Error('WebGL2 unavailable');const gl=this.gl;this.main=makeGLProgram(gl,vertexShader,fragShader);this.lines=makeGLProgram(gl,lineVS,lineFS);this.buffers=new Map();this.camera={yaw:-1.25,pitch:.37,distance:1050,target:[0,15,126]};this.stats={drawn:0};this.lastItems=[];this.st=0;gl.enable(gl.DEPTH_TEST);gl.depthFunc(gl.LEQUAL);gl.enable(gl.CULL_FACE);gl.cullFace(gl.BACK);}
 resize(){const c=this.canvas,dpr=Math.min(2,window.devicePixelRatio||1),w=Math.max(1,Math.floor(c.clientWidth*dpr)),h=Math.max(1,Math.floor(c.clientHeight*dpr));if(c.width!==w||c.height!==h){c.width=w;c.height=h;}this.gl.viewport(0,0,w,h);}
 orbit(dx,dy){this.camera.yaw+=dx*.005;this.camera.pitch=Math.max(-.15,Math.min(1.47,this.camera.pitch+dy*.005));}
 zoom(delta){this.camera.distance=Math.max(320,Math.min(2000,this.camera.distance*Math.exp(delta*.001)));}
 viewPreset(which){if(which==='front'){this.camera.yaw=-Math.PI/2;this.camera.pitch=0;}else if(which==='top'){this.camera.yaw=-Math.PI/2;this.camera.pitch=1.46;}else if(which==='side'){this.camera.yaw=-.08;this.camera.pitch=.03;}else{this.camera.yaw=-1.25;this.camera.pitch=.37;}this.camera.distance=1000;this.camera.target=[0,15,126];}
 getVP(){const c=this.canvas,{yaw,pitch,distance,target}=this.camera,eye=add(target,[distance*Math.cos(pitch)*Math.cos(yaw),distance*Math.cos(pitch)*Math.sin(yaw),distance*Math.sin(pitch)]);return multiply4(perspective(48*Math.PI/180,c.width/c.height,1,5000),view(eye,target));}
 buffer(g,meshes){const gl=this.gl;const key=g.type==='mesh'?'mesh:'+g.meshKey:JSON.stringify(g);if(this.buffers.has(key))return this.buffers.get(key);let geo=getGeom(g,meshes);const vao=gl.createVertexArray();gl.bindVertexArray(vao);const p=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,p);gl.bufferData(gl.ARRAY_BUFFER,geo.vertices,gl.STATIC_DRAW);gl.vertexAttribPointer(0,3,gl.FLOAT,false,0,0);gl.enableVertexAttribArray(0);const n=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,n);gl.bufferData(gl.ARRAY_BUFFER,geo.normals,gl.STATIC_DRAW);gl.vertexAttribPointer(1,3,gl.FLOAT,false,0,0);gl.enableVertexAttribArray(1);gl.bindVertexArray(null);const o={vao,count:geo.vertices.length/3};this.buffers.set(key,o);return o;}
 draw(machine,meshes,selected){this.resize();const gl=this.gl,VP=this.getVP();gl.clearColor(.052,.078,.109,1);gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);this.drawGrid(VP);
 gl.useProgram(this.main);const loc={model:gl.getUniformLocation(this.main,'uModel'),mvp:gl.getUniformLocation(this.main,'uMVP'),color:gl.getUniformLocation(this.main,'uColor'),flat:gl.getUniformLocation(this.main,'uFlat')};gl.uniform1i(loc.flat,0);
 const objs=instances(machine,meshes,selected);this.lastItems=objs.filter(o=>!o.id.startsWith('station')||Number(o.id.slice(7))<=machine.turret.stationCount);for(const it of objs){const m=modelMatrix(it.pose),mvp=multiply4(VP,m),geo=this.buffer(it.geom,meshes);gl.uniformMatrix4fv(loc.model,false,m);gl.uniformMatrix4fv(loc.mvp,false,mvp);let color=rgb(it.color);if(it.selected)color=color.map(x=>Math.min(1,x*1.28+.12));gl.uniform3fv(loc.color,color);gl.bindVertexArray(geo.vao);gl.disable(gl.CULL_FACE);gl.drawArrays(gl.TRIANGLES,0,geo.count);}gl.bindVertexArray(null);this.stats.drawn=objs.length;}
 drawPath(points){if(!points||points.length<2)return;const gl=this.gl,flat=new Float32Array(points.flat());gl.useProgram(this.lines);gl.uniformMatrix4fv(gl.getUniformLocation(this.lines,'uVP'),false,this.getVP());gl.uniform3fv(gl.getUniformLocation(this.lines,'uColor'),[.22,.89,.80]);if(!this.pathBuf)this.pathBuf=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,this.pathBuf);gl.bufferData(gl.ARRAY_BUFFER,flat,gl.DYNAMIC_DRAW);gl.vertexAttribPointer(0,3,gl.FLOAT,false,0,0);gl.enableVertexAttribArray(0);gl.disable(gl.DEPTH_TEST);gl.drawArrays(gl.LINE_STRIP,0,points.length);gl.enable(gl.DEPTH_TEST);}
 drawGrid(VP){const gl=this.gl;gl.useProgram(this.lines);gl.uniformMatrix4fv(gl.getUniformLocation(this.lines,'uVP'),false,VP);gl.uniform3fv(gl.getUniformLocation(this.lines,'uColor'),[.12,.19,.245]);if(!this.gridBuf){this.gridBuf=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,this.gridBuf);gl.bufferData(gl.ARRAY_BUFFER,gridLines,gl.STATIC_DRAW);}gl.bindBuffer(gl.ARRAY_BUFFER,this.gridBuf);gl.vertexAttribPointer(0,3,gl.FLOAT,false,0,0);gl.enableVertexAttribArray(0);gl.drawArrays(gl.LINES,0,gridLines.length/3);}

 // Local-parent-axis move handles for machine assembly editing. Handles change mount
 // coordinates, never NC X/Z values. The viewer displays only the resulting pose.
 mountHandles(machine,id){
  if(id.startsWith('station'))id='turretDisk';
  const c=machine.components.find(x=>x.id===id);if(!c)return [];
  const o=getPose(machine,id).p;
  const parent=c.parent?getPose(machine,c.parent):pose();
  const color=[[1,.37,.32],[.42,.92,.59],[.38,.64,1]];
  return [0,1,2].map(i=>({index:i,o,end:add(o,mul(parent.r.map(row=>row[i]),65)),color:color[i]}));
 }
 project(p){const m=this.getVP(),w=this.canvas.clientWidth,h=this.canvas.clientHeight;
  const x=m[0]*p[0]+m[4]*p[1]+m[8]*p[2]+m[12],y=m[1]*p[0]+m[5]*p[1]+m[9]*p[2]+m[13],z=m[3]*p[0]+m[7]*p[1]+m[11]*p[2]+m[15];
  if(z<=0)return null;return [(x/z*.5+.5)*w,(.5-y/z*.5)*h];
 }
 mountHit(machine,id,x,y){let hit=null;
  for(const h of this.mountHandles(machine,id)){
   const a=this.project(h.o),b=this.project(h.end);if(!a||!b)continue;
   const vx=b[0]-a[0],vy=b[1]-a[1],len=Math.hypot(vx,vy);if(len<8)continue;
   const t=((x-a[0])*vx+(y-a[1])*vy)/(len*len);
   if(t<.36||t>1.4)continue;
   const cx=a[0]+Math.max(.36,Math.min(1,t))*vx,cy=a[1]+Math.max(.36,Math.min(1,t))*vy;
   const d=Math.hypot(cx-x,cy-y);if(d<16 && (!hit||d<hit.distance))hit={index:h.index,distance:d,dir:[vx/len,vy/len],pixelsPerMm:len/65};
  }return hit;
 }
 drawGizmo(machine,id){const gl=this.gl;
  gl.disable(gl.DEPTH_TEST);gl.useProgram(this.lines);
  gl.uniformMatrix4fv(gl.getUniformLocation(this.lines,'uVP'),false,this.getVP());
  if(!this.gizmoBuf)this.gizmoBuf=gl.createBuffer();
  for(const h of this.mountHandles(machine,id)){
   const delta=mul(sub(h.end,h.o),.16),perp=[-delta[1],delta[0],delta[2]];
   const a=sub(sub(h.end,delta),mul(perp,.25)),b=add(sub(h.end,delta),mul(perp,.25));
   const vertices=new Float32Array([...h.o,...h.end,...a,...h.end,...b,...h.end]);
   gl.uniform3fv(gl.getUniformLocation(this.lines,'uColor'),h.color);
   gl.bindBuffer(gl.ARRAY_BUFFER,this.gizmoBuf);gl.bufferData(gl.ARRAY_BUFFER,vertices,gl.DYNAMIC_DRAW);
   gl.vertexAttribPointer(0,3,gl.FLOAT,false,0,0);gl.enableVertexAttribArray(0);
   gl.drawArrays(gl.LINES,0,vertices.length/3);
  }gl.enable(gl.DEPTH_TEST);
 }
 // Coarse projected center selection; exact CAD face selection is deliberately not claimed.
 pick(x,y){const VP=this.getVP(),w=this.canvas.clientWidth,h=this.canvas.clientHeight;let best=null;for(const item of this.lastItems){const p=item.pose.p;const q=[VP[0]*p[0]+VP[4]*p[1]+VP[8]*p[2]+VP[12],VP[1]*p[0]+VP[5]*p[1]+VP[9]*p[2]+VP[13],VP[3]*p[0]+VP[7]*p[1]+VP[11]*p[2]+VP[15]];if(q[2]<=0)continue;const sx=(q[0]/q[2]*.5+.5)*w,sy=(.5-q[1]/q[2]*.5)*h,d=Math.hypot(sx-x,sy-y);const t=d+(item.geom.type==='box'?-4:0);if(d<32&&(!best||t<best.t))best={id:item.id,t};}return best?.id||null;}
}

// CPU Canvas2D fallback. It renders the SAME instances and world poses as WebGL,
// so it keeps all editing and NC playback available on systems where WebGL2 is disabled.
// For high-poly STEP meshes this is a visualization fallback, not CAD/B-rep processing.
export class CanvasLatheRenderer {
 constructor(canvas){this.canvas=canvas;this.ctx=canvas.getContext('2d');if(!this.ctx)throw Error('Neither WebGL2 nor Canvas2D is available');this.camera={yaw:-1.25,pitch:.37,distance:1060,target:[0,15,126]};this.buffers=new Map();this.lastItems=[];this.stats={drawn:0};this.mode='Canvas 2D fallback';}
 resize(){const dpr=Math.min(1.5,window.devicePixelRatio||1),w=Math.max(1,Math.round(this.canvas.clientWidth*dpr)),h=Math.max(1,Math.round(this.canvas.clientHeight*dpr));if(this.canvas.width!==w||this.canvas.height!==h){this.canvas.width=w;this.canvas.height=h;}this.ctx.setTransform(dpr,0,0,dpr,0,0);}
 orbit(dx,dy){this.camera.yaw+=dx*.005;this.camera.pitch=Math.max(-.15,Math.min(1.47,this.camera.pitch+dy*.005));}
 zoom(delta){this.camera.distance=Math.max(310,Math.min(2300,this.camera.distance*Math.exp(delta*.001)));}
 viewPreset(which){if(which==='front'){this.camera.yaw=-Math.PI/2;this.camera.pitch=0;}else if(which==='top'){this.camera.yaw=-Math.PI/2;this.camera.pitch=1.46;}else if(which==='side'){this.camera.yaw=-.08;this.camera.pitch=.03;}else{this.camera.yaw=-1.25;this.camera.pitch=.37;}this.camera.distance=1000;this.camera.target=[0,15,126];}
 getVP(){if(this._vp)return this._vp;const {yaw,pitch,distance,target}=this.camera;const eye=add(target,[distance*Math.cos(pitch)*Math.cos(yaw),distance*Math.cos(pitch)*Math.sin(yaw),distance*Math.sin(pitch)]);this._vp=multiply4(perspective(48*Math.PI/180,this.canvas.width/Math.max(1,this.canvas.height),1,5000),view(eye,target));return this._vp;}
 project(p){const m=this.getVP(),w=this.canvas.clientWidth,h=this.canvas.clientHeight,x=m[0]*p[0]+m[4]*p[1]+m[8]*p[2]+m[12],y=m[1]*p[0]+m[5]*p[1]+m[9]*p[2]+m[13],q=m[3]*p[0]+m[7]*p[1]+m[11]*p[2]+m[15];if(q<=.01)return null;return [(x/q*.5+.5)*w,(.5-y/q*.5)*h,q];}
 mountHandles(machine,id){if(id.startsWith('station'))id='turretDisk';const c=machine.components.find(x=>x.id===id);if(!c)return [];const o=getPose(machine,id).p,parent=c.parent?getPose(machine,c.parent):pose(),color=['#ff837d','#6ed79d','#6eabff'];return [0,1,2].map(i=>({index:i,o,end:add(o,mul(parent.r.map(row=>row[i]),65)),color:color[i]}));}
 mountHit(machine,id,x,y){let hit=null;for(const h of this.mountHandles(machine,id)){const a=this.project(h.o),b=this.project(h.end);if(!a||!b)continue;const vx=b[0]-a[0],vy=b[1]-a[1],len=Math.hypot(vx,vy);if(len<8)continue;const t=((x-a[0])*vx+(y-a[1])*vy)/(len*len);if(t<.36||t>1.4)continue;const cx=a[0]+Math.max(.36,Math.min(1,t))*vx,cy=a[1]+Math.max(.36,Math.min(1,t))*vy,d=Math.hypot(cx-x,cy-y);if(d<16&&(!hit||d<hit.distance))hit={index:h.index,distance:d,dir:[vx/len,vy/len],pixelsPerMm:len/65};}return hit;}
 drawGizmo(machine,id){const ctx=this.ctx;for(const h of this.mountHandles(machine,id)){const a=this.project(h.o),b=this.project(h.end);if(!a||!b)continue;ctx.save();ctx.strokeStyle=h.color;ctx.lineWidth=3;ctx.beginPath();ctx.moveTo(a[0],a[1]);ctx.lineTo(b[0],b[1]);ctx.stroke();ctx.fillStyle=h.color;ctx.beginPath();ctx.arc(b[0],b[1],6,0,Math.PI*2);ctx.fill();ctx.restore();}}
 draw(machine,meshes,selected){this.resize();this._vp=null;const ctx=this.ctx,w=this.canvas.clientWidth,h=this.canvas.clientHeight;
  ctx.clearRect(0,0,w,h);const grad=ctx.createLinearGradient(0,0,0,h);grad.addColorStop(0,'#172636');grad.addColorStop(1,'#0b1520');ctx.fillStyle=grad;ctx.fillRect(0,0,w,h);
  ctx.lineWidth=.7;ctx.strokeStyle='rgba(126,169,189,.11)';for(let i=-7;i<=7;i++){let a=this.project([-450,i*45,-30]),b=this.project([450,i*45,-30]);if(a&&b){ctx.beginPath();ctx.moveTo(...a.slice(0,2));ctx.lineTo(...b.slice(0,2));ctx.stroke();}}
  const items=instances(machine,meshes,selected);this.lastItems=items;const polygons=[];let count=0;
  for(const item of items){const geom=getGeom(item.geom,meshes),p=item.pose,verts=geom.vertices;let minX=1e8,minY=1e8,maxX=-1e8,maxY=-1e8;
    // Extremely dense STEP models remain usable in CPU mode at lower visual detail.
    const stride=Math.max(1,Math.ceil((verts.length/9)/8500));
    for(let k=0;k<verts.length;k+=9*stride){const a=pt(p,[verts[k],verts[k+1],verts[k+2]]),b=pt(p,[verts[k+3],verts[k+4],verts[k+5]]),c=pt(p,[verts[k+6],verts[k+7],verts[k+8]]);const ap=this.project(a),bp=this.project(b),cp=this.project(c);if(!ap||!bp||!cp)continue;
      const normal=cross(sub(b,a),sub(c,a)),nlen=Math.hypot(...normal)||1,lighting=.44+.48*Math.abs(dotted(normal,[-.47,-.31,.84])/nlen);const hex=item.color||'#839eac',base=[1,3,5].map(i=>parseInt(hex.slice(i,i+2),16));const shade='rgb('+base.map(n=>Math.min(250,Math.round(n*lighting))).join(',')+')';
      minX=Math.min(minX,ap[0],bp[0],cp[0]);minY=Math.min(minY,ap[1],bp[1],cp[1]);maxX=Math.max(maxX,ap[0],bp[0],cp[0]);maxY=Math.max(maxY,ap[1],bp[1],cp[1]);polygons.push({p:[ap,bp,cp],depth:(ap[2]+bp[2]+cp[2])/3,color:shade});count++;
    }
    item.screenBounds=minX===1e8?null:[minX,minY,maxX,maxY];
  }
  polygons.sort((a,b)=>b.depth-a.depth);for(const tri of polygons){ctx.fillStyle=tri.color;ctx.beginPath();ctx.moveTo(tri.p[0][0],tri.p[0][1]);ctx.lineTo(tri.p[1][0],tri.p[1][1]);ctx.lineTo(tri.p[2][0],tri.p[2][1]);ctx.closePath();ctx.fill();}
  const chosen=items.filter(i=>i.id===selected&&i.screenBounds);if(chosen.length){const b=[Math.min(...chosen.map(i=>i.screenBounds[0])),Math.min(...chosen.map(i=>i.screenBounds[1])),Math.max(...chosen.map(i=>i.screenBounds[2])),Math.max(...chosen.map(i=>i.screenBounds[3]))];const x=b[0]-6,y=b[1]-6,ww=b[2]-b[0]+12,hh=b[3]-b[1]+12;ctx.save();ctx.strokeStyle='#72e1d6';ctx.lineWidth=1.6;ctx.setLineDash([6,5]);ctx.strokeRect(x,y,ww,hh);ctx.restore();}
  this.stats.drawn=count;
 }
 drawPath(points){if(!points||points.length<2)return;const ctx=this.ctx;ctx.strokeStyle='#4de4cc';ctx.lineWidth=2.5;ctx.beginPath();let opened=false;for(const p of points){const q=this.project(p);if(!q)continue;if(!opened){ctx.moveTo(q[0],q[1]);opened=true;}else ctx.lineTo(q[0],q[1]);}ctx.stroke();}
 pick(x,y){const possibles=this.lastItems.filter(i=>i.screenBounds&&x>=i.screenBounds[0]-4&&x<=i.screenBounds[2]+4&&y>=i.screenBounds[1]-4&&y<=i.screenBounds[3]+4);possibles.sort((a,b)=>(a.screenBounds[2]-a.screenBounds[0])*(a.screenBounds[3]-a.screenBounds[1])-(b.screenBounds[2]-b.screenBounds[0])*(b.screenBounds[3]-b.screenBounds[1]));return possibles[0]?.id||null;}
}
