// 3-axis, fixed +Z flat-end milling. Cell-centre heightfield approximation;
// no undercuts, tilted cutters, turning inserts or collision verification.
export class HeightfieldStock{
 constructor(stock,samples){
  if(!stock?.size?.every(v=>Number.isFinite(v)&&v>0)||stock.size.length!==3||!stock.center?.every(Number.isFinite)||stock.center.length!==3||!Number.isFinite(stock.cell)||stock.cell<=0)throw Error('Invalid heightfield stock');
  if(!Array.isArray(samples)||samples.length>100000)throw Error('Stock sample limit');
  this.stock=stock;this.samples=samples;this.nx=Math.ceil(stock.size[0]/stock.cell);this.ny=Math.ceil(stock.size[1]/stock.cell);
  if(this.nx*this.ny>50000000)throw Error('Stock resolution limit');
  this.dx=stock.size[0]/this.nx;this.dy=stock.size[1]/this.ny;this.x0=stock.center[0]-stock.size[0]/2;this.y0=stock.center[1]-stock.size[1]/2;
  this.bottom=stock.center[2]-stock.size[2]/2;this.top=stock.center[2]+stock.size[2]/2;this.heights=new Float64Array(this.nx*this.ny);this.reset();
  let previous=-Infinity;
  for(const s of samples){if(!Number.isFinite(s.time)||s.time<previous||s.tip?.length!==3||!s.tip.every(Number.isFinite)||![s.radius,s.cut_length].every(Number.isFinite))throw Error('Invalid stock samples');previous=s.time;}
 }
 reset(){this.heights.fill(this.top);this.index=1;this.time=-Infinity;}
 cut(a,b){
  if(a.tool!==b.tool||b.motion===0||!(b.tool>0&&b.radius>0&&b.cut_length>0))return;
  const [ax,ay,az]=a.tip,[bx,by,bz]=b.tip;
  const vx=bx-ax,vy=by-ay,d=vx*vx+vy*vy;
  const r=b.radius,dz=bz-az;
  const ix0=Math.max(0,Math.floor((Math.min(ax,bx)-r-this.x0)/this.dx)),ix1=Math.min(this.nx-1,Math.floor((Math.max(ax,bx)+r-this.x0)/this.dx));
  const iy0=Math.max(0,Math.floor((Math.min(ay,by)-r-this.y0)/this.dy)),iy1=Math.min(this.ny-1,Math.floor((Math.max(ay,by)+r-this.y0)/this.dy));
  if(dz===0){
   // The horizontal sweep is a capsule. Intersect each row once, then fill
   // its contiguous cell interval: no per-cell square root or projection.
   const low=Math.max(this.bottom,az),length=Math.sqrt(d),nx=length?-vy*r/length:0,ny=length?vx*r/length:0;
   const polygon=[[ax+nx,ay+ny],[bx+nx,by+ny],[bx-nx,by-ny],[ax-nx,ay-ny]];
   for(let y=iy0;y<=iy1;y++){
    const py=this.y0+(y+.5)*this.dy;let left=Infinity,right=-Infinity;
    for(const [cx,cy] of [[ax,ay],[bx,by]]){const dy=py-cy;if(Math.abs(dy)<=r){const w=Math.sqrt(Math.max(0,r*r-dy*dy));left=Math.min(left,cx-w);right=Math.max(right,cx+w);}}
    if(length)for(let i=0;i<4;i++){
     const [x1,y1]=polygon[i],[x2,y2]=polygon[(i+1)%4];if(py<Math.min(y1,y2)||py>Math.max(y1,y2))continue;
     if(y1===y2){left=Math.min(left,x1,x2);right=Math.max(right,x1,x2);}else{const x=x1+(py-y1)*(x2-x1)/(y2-y1);left=Math.min(left,x);right=Math.max(right,x);}
    }
    const start=Math.max(ix0,Math.ceil((left-this.x0)/this.dx-.5)),end=Math.min(ix1,Math.floor((right-this.x0)/this.dx-.5));
    const row=y*this.nx;
    for(let x=start;x<=end;x++){
     const k=row+x,h=this.heights[k];if(low>=h)continue;
     if(az+b.cut_length<h-1e-8)throw Error('Undercut is outside the heightfield model');this.heights[k]=low;
    }
   }
   return;
  }
  const minimum=Math.max(this.bottom,Math.min(az,bz));
  for(let y=iy0;y<=iy1;y++)for(let x=ix0;x<=ix1;x++){
   const k=y*this.nx+x,h=this.heights[k];if(minimum>=h)continue;
   const px=this.x0+(x+.5)*this.dx,py=this.y0+(y+.5)*this.dy;
   // Local contact interval of the swept cylindrical cutter, not the global minimum Z.
   let enter=0,exit=1;
   if(d>1e-16){
    const q=((px-ax)*vx+(py-ay)*vy)/d;
    const perpendicular=(px-ax-vx*q)**2+(py-ay-vy*q)**2;
    if(perpendicular>r*r)continue;
    const half=Math.sqrt(Math.max(0,(r*r-perpendicular)/d));
    enter=Math.max(0,q-half);exit=Math.min(1,q+half);if(enter>exit)continue;
   }else if((px-ax)**2+(py-ay)**2>r*r)continue;
   const low=Math.max(this.bottom,az+dz*(dz>=0?enter:exit));
   if(low>=h)continue;
   if(az+dz*(dz>=0?exit:enter)+b.cut_length<h-1e-8)throw Error('Undercut is outside the heightfield model');
   this.heights[k]=low;
  }
 }
 seek(time){
  if(!Number.isFinite(time))throw Error('Invalid stock time');
  if(time<this.time)this.reset();
  while(this.index<this.samples.length){
   const a=this.samples[this.index-1],b=this.samples[this.index];
   if(time<a.time)break;
   if(time>=b.time){this.cut(a,b);this.index++;}
   else{const q=(time-a.time)/(b.time-a.time);this.cut(a,{...b,tip:a.tip.map((v,k)=>v+(b.tip[k]-v)*q)});break;}
  }
  this.time=time;return this;
 }
 mesh(){
  let positions=new Float32Array(Math.max(1536,(this.nx+this.ny)*48)),indices=new Uint32Array(positions.length/2),np=0,ni=0,remaining=0;
  const quad=(a,b,c,d)=>{if(np+12>positions.length){const next=new Float32Array(positions.length*2);next.set(positions);positions=next;}if(ni+6>indices.length){const next=new Uint32Array(indices.length*2);next.set(indices);indices=next;}const i=np/3;positions.set(a,np);positions.set(b,np+3);positions.set(c,np+6);positions.set(d,np+9);np+=12;indices.set([i,i+1,i+2,i,i+2,i+3],ni);ni+=6;};
  // Merge coplanar rectangles instead of tessellating every flat cell twice.
  const surfaces=(bottom)=>{
   const used=new Uint8Array(this.nx*this.ny);
   for(let y=0;y<this.ny;y++)for(let x=0;x<this.nx;x++){
    const k=y*this.nx+x,h=this.heights[k];if(used[k]||h<=this.bottom+1e-9)continue;
    const same=(xx,yy)=>!used[yy*this.nx+xx]&&this.heights[yy*this.nx+xx]>this.bottom+1e-9&&(bottom||this.heights[yy*this.nx+xx]===h);
    let w=1,rows=1;while(x+w<this.nx&&same(x+w,y))w++;
    outer:while(y+rows<this.ny){for(let xx=x;xx<x+w;xx++)if(!same(xx,y+rows))break outer;rows++;}
    for(let yy=y;yy<y+rows;yy++)used.fill(1,yy*this.nx+x,yy*this.nx+x+w);
    const a=this.x0+x*this.dx,b=a+w*this.dx,c=this.y0+y*this.dy,d=c+rows*this.dy,z=bottom?this.bottom:h;
    if(bottom)quad([a,d,z],[b,d,z],[b,c,z],[a,c,z]);else quad([a,c,z],[b,c,z],[b,d,z],[a,d,z]);
   }
  };surfaces(false);surfaces(true);
  for(let y=0;y<this.ny;y++)for(let x=0;x<this.nx;x++){
   const h=this.heights[y*this.nx+x],a=this.x0+x*this.dx,b=a+this.dx,c=this.y0+y*this.dy,d=c+this.dy;remaining+=(h-this.bottom)*this.dx*this.dy;
   if(h<=this.bottom+1e-9)continue;
   const left=x?this.heights[y*this.nx+x-1]:this.bottom,right=x+1<this.nx?this.heights[y*this.nx+x+1]:this.bottom;
   const front=y?this.heights[(y-1)*this.nx+x]:this.bottom,back=y+1<this.ny?this.heights[(y+1)*this.nx+x]:this.bottom;
   if(h>left)quad([a,d,left],[a,c,left],[a,c,h],[a,d,h]);
   if(h>right)quad([b,c,right],[b,d,right],[b,d,h],[b,c,h]);
   if(h>front)quad([a,c,front],[b,c,front],[b,c,h],[a,c,h]);
   if(h>back)quad([b,d,back],[a,d,back],[a,d,h],[b,d,h]);
  }
  const before=this.stock.size.reduce((a,b)=>a*b,1);
  return {positions:positions.slice(0,np),indices:indices.slice(0,ni),before,after:remaining,time:this.time,cell:this.stock.cell};
 }
}
