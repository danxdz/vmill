import {decodeStockPacket} from './stockPacket.mjs';
let sequence=0;
// One native lane computes ahead; prepared meshes are never displayed here.
export class StockFrameBuffer {
 constructor(invoke,spec,cell,source){
  this.invoke=invoke;this.id=Date.now()*1000+(sequence++%1000);this.active=true;this.plan=0;this.queue=[];this.expected=NaN;this.step=NaN;this.mesh=null;this.capacity=6;
  this.tail=invoke('stock_configure',{id:this.id,lane:'playback',spec:{...spec,cell},samples:source.samples,primitives:source.primitives});
  this.tail.catch(()=>{});
 }
 schedule(time,plan=this.plan){
  const task=this.tail.then(async()=>{
   if(!this.active||plan!==this.plan)throw Error('Stock frame superseded');
   const packet=await this.invoke('stock_seek',{id:this.id,lane:'playback',time,full:this.mesh===null});
   if(!this.active)throw Error('Stock frame superseded');
   this.mesh=decodeStockPacket(packet,this.mesh);
   if(this.mesh.transfer_bytes>8*1024*1024)this.capacity=2;
   if(plan!==this.plan)throw Error('Stock frame superseded');
   if(Math.abs(this.mesh.time-time)>1e-8)throw Error('Stock frame timestamp mismatch');
   return this.mesh;
  });
  // Preserve serialization even when a queued, obsolete request is discarded.
  this.tail=task.then(()=>{},e=>{if(this.active&&plan===this.plan)throw e;});this.tail.catch(()=>{});task.catch(()=>{});
  return task;
 }
 async next(from,end,rate){
  if(!Number.isFinite(rate)||rate<=0)throw Error('Invalid stock playback rate');
  const step=rate/30;
  if(Math.abs(this.expected-from)>1e-8||!Number.isFinite(this.expected)||this.step!==step){this.plan++;this.queue=[];this.expected=from;this.step=step;}
  while(this.queue.length<this.capacity){
   const start=this.queue.at(-1)?.time??this.expected;if(start>=end-1e-9)break;
   const time=Math.min(end,start+step);this.queue.push({time,promise:this.schedule(time)});
  }
  const frame=this.queue.shift();if(!frame)return this.exact(end);
  this.expected=frame.time;
  const mesh=await frame.promise;return mesh;
 }
 exact(time){this.plan++;this.queue=[];this.expected=time;this.step=NaN;return this.schedule(time);}
 dispose(){if(!this.active)return;this.active=false;this.plan++;this.queue=[];void this.invoke('stock_cancel',{id:this.id,lane:'playback'}).catch(()=>{});}
}
