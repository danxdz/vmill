import {OrthographicCamera,PerspectiveCamera} from 'three';
// Match the visible height at the orbit target, including an orthographic zoom.
export function projectCamera(camera,target,mode,aspect){
 const distance=Math.max(.001,camera.position.distanceTo(target));
 const height=camera.isOrthographicCamera?(camera.top-camera.bottom)/camera.zoom:2*distance*Math.tan(camera.fov*Math.PI/360)/camera.zoom;
 const next=mode==='orthographic'?new OrthographicCamera(-height*aspect/2,height*aspect/2,height/2,-height/2,.001,camera.far):new PerspectiveCamera(28,aspect,.001,camera.far);
 next.position.copy(camera.position);next.quaternion.copy(camera.quaternion);next.up.copy(camera.up);
 if(next.isOrthographicCamera)next.manual=true;
 else next.position.copy(target).addScaledVector(camera.position.clone().sub(target).normalize(),height/(2*Math.tan(next.fov*Math.PI/360)));
 next.updateProjectionMatrix();next.updateMatrixWorld(true);return next;
}
export function resizeOrthographic(camera,aspect){
 if(!camera.isOrthographicCamera)return;
 const height=camera.top-camera.bottom;camera.left=-height*aspect/2;camera.right=-camera.left;camera.updateProjectionMatrix();
}
