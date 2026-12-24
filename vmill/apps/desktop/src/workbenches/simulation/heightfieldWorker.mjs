import {HeightfieldStock} from './heightfieldStock.mjs';
let stock=null;
self.onmessage=({data})=>{try{
 if(data.type==='configure')stock=new HeightfieldStock(data.stock,data.samples);
 if(!stock)throw Error('Stock not configured');
 stock.seek(data.time);const result=stock.mesh();self.postMessage({id:data.id,result},[result.positions.buffer,result.indices.buffer]);
}catch(e){self.postMessage({id:data.id,error:String(e)});}};
