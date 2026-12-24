import {initPocketEngine} from './pocketBoolean.mjs';
import {CollisionScene} from './collisionGeometry.mjs';
let assets={},scene=new CollisionScene();
self.onmessage=async({data})=>{
 if(data.type==='assets'){scene.dispose();scene=new CollisionScene();assets=data.assets;return;}
 try{await initPocketEngine();const result=scene.check(data.machine,assets,data.options);self.postMessage({id:data.id,result});}
 catch(e){self.postMessage({id:data.id,error:String(e.message??e)});}
};
