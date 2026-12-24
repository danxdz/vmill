import test from 'node:test';
import assert from 'node:assert/strict';
import {PerspectiveCamera,OrthographicCamera,Vector3} from '../apps/desktop/node_modules/three/build/three.module.js';
import {freeControls} from '../apps/desktop/src/shared/partveoControls.mjs';
class Canvas extends EventTarget{
 constructor(){super();this.style={};this.clientHeight=600;}
 getBoundingClientRect(){return{left:0,top:0,width:800,height:600};}
 setPointerCapture(){} releasePointerCapture(){}
}
function setup(ortho=false){const el=new Canvas(),cam=ortho?new OrthographicCamera(-400,400,300,-300,.01,10000):new PerspectiveCamera(35,4/3,.01,10000);cam.position.set(0,0,1000);cam.lookAt(0,0,0);cam.updateMatrixWorld(true);return{el,cam,c:freeControls(cam,el)};}
function wheel(el,deltaY=-120,deltaMode=0){const e=new Event('wheel',{cancelable:true});Object.assign(e,{deltaY,deltaMode,clientX:640,clientY:240});el.dispatchEvent(e);}
function settle(c,fps=60){for(let i=0;i<fps;i++)c.update(1/fps);}
const close=(a,b,tol=1e-7)=>assert.ok(Math.abs(a-b)<tol,`${a} != ${b}`);
for(const ortho of[false,true])test(`wheel zoom eases toward cursor without an initial jump (${ortho?'orthographic':'perspective'})`,()=>{
 const {cam,el,c}=setup(ortho),n=new Vector3(.6,.2,.5),point=n.clone().unproject(cam);point.z=0;
 if(!ortho){const ray=n.clone().unproject(cam).sub(cam.position);point.copy(cam.position).addScaledVector(ray,-cam.position.z/ray.z);}
 const before=cam.position.clone(),distance=cam.position.distanceTo(c.target);wheel(el);assert.ok(cam.position.equals(before));assert.equal(cam.zoom,1);
 c.update(1/60);const first=ortho?Math.log(cam.zoom):Math.log(distance/cam.position.distanceTo(c.target));assert.ok(first>0&&first<.025);
 settle(c);const final=ortho?Math.log(cam.zoom):Math.log(distance/cam.position.distanceTo(c.target));close(final,.066);
 const projected=point.clone().project(cam);close(projected.x,.6);close(projected.y,.2);c.dispose();
});
test('zoom smoothing is independent of normal frame rate and normalizes wheel units',()=>{
 const distances=[];for(const[fps,delta,mode]of[[30,-120,0],[120,-3,1],[60,-1,2]]){const{cam,el,c}=setup();wheel(el,delta,mode);settle(c,fps);distances.push(cam.position.distanceTo(c.target));c.dispose();}close(distances[0],distances[1]);close(distances[0],distances[2]);
});
test('zoom respects distance limits and cancels inertia when disabled or dragging starts',()=>{
 const{cam,el,c}=setup();c.minDistance=990;wheel(el);settle(c);close(cam.position.distanceTo(c.target),990);
 wheel(el,120);c.enabled=false;c.update(1/60);const frozen=cam.position.clone();c.enabled=true;settle(c);assert.ok(cam.position.equals(frozen));
 wheel(el);const down=new Event('pointerdown');Object.assign(down,{button:0,shiftKey:false,altKey:false,clientX:400,clientY:300,pointerId:1});el.dispatchEvent(down);settle(c);assert.ok(cam.position.equals(frozen));c.dispose();wheel(el);settle(c);assert.ok(cam.position.equals(frozen));
});
