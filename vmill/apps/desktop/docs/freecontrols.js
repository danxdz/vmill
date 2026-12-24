/**
 * Free CAD-style camera interaction adapted for VMill Docs from the PartVeo
 * Drawing Studio freecontrols.js (feat/drawing-studio-one-app).
 * Unlike OrbitControls, the camera's up vector can rotate: no polar lock.
 * Left: orbit around picked point, Alt+left: roll, right/middle/Shift+left: pan,
 * wheel: zoom toward cursor. The geometry is never transformed by the camera.
 */
import * as THREE from 'three';

export function freeControls(camera, element, options = {}) {
  const listeners = new Set();
  const state = {
    target: new THREE.Vector3(), minDistance: .1, maxDistance: 1e6,
    rotateSpeed: .009, enabled: true,
    update() { return false; },
    addEventListener(type, cb) { if (type === 'change') listeners.add(cb); },
    removeEventListener(type, cb) { if (type === 'change') listeners.delete(cb); },
    setCamera(next) { camera = next; },
    dispose() {
      element.removeEventListener('pointerdown', pointerDown);
      element.removeEventListener('pointermove', pointerMove);
      element.removeEventListener('pointerup', pointerEnd);
      element.removeEventListener('pointercancel', pointerEnd);
      element.removeEventListener('lostpointercapture', lostCapture);
      element.removeEventListener('wheel', wheel);
      element.removeEventListener('contextmenu', contextMenu);
      listeners.clear();
    }
  };
  let drag = null;
  const pivot = new THREE.Vector3(), v = new THREE.Vector3(), axis = new THREE.Vector3(), quat = new THREE.Quaternion();
  const notify = () => { for (const f of listeners) f(); };
  const contextMenu = e => e.preventDefault();
  const ndcOf = e => {const r = element.getBoundingClientRect();return new THREE.Vector2((e.clientX-r.left)/Math.max(1,r.width)*2-1,-((e.clientY-r.top)/Math.max(1,r.height)*2-1));};
  const turn = (q, centre) => {
    v.subVectors(camera.position, centre).applyQuaternion(q);
    camera.position.copy(centre).add(v);
    v.subVectors(state.target, centre).applyQuaternion(q);
    state.target.copy(centre).add(v);
    camera.up.applyQuaternion(q).normalize();
    camera.lookAt(state.target);
    camera.updateMatrixWorld(true);
  };
  function pointerDown(e) {
    if (!state.enabled || (e.pointerType === 'mouse' && e.button !== 0 && e.button !== 1 && e.button !== 2)) return;
    const mode = e.button === 0 && !e.shiftKey ? (e.altKey ? 'roll' : 'orbit') : 'pan';
    drag = { id:e.pointerId, mode, x:e.clientX, y:e.clientY };
    pivot.copy(state.target);
    if (mode === 'orbit' && typeof options.pick === 'function') {
      const point = options.pick(ndcOf(e),camera);
      if (point) pivot.copy(point);
    }
    try { element.setPointerCapture(e.pointerId); } catch (_) {}
  }
  function pointerMove(e) {
    if (!drag || drag.id !== e.pointerId || !state.enabled) return;
    const dx=e.clientX-drag.x,dy=e.clientY-drag.y;drag.x=e.clientX;drag.y=e.clientY;
    if (!dx&&!dy) return;
    if (drag.mode==='orbit') {
      axis.set(dy,dx,0).normalize().applyQuaternion(camera.quaternion);
      quat.setFromAxisAngle(axis,-Math.hypot(dx,dy)*state.rotateSpeed);
      turn(quat,pivot);options.onRotate?.();
    } else if (drag.mode==='roll') {
      axis.subVectors(state.target,camera.position).normalize();
      quat.setFromAxisAngle(axis,dx*state.rotateSpeed);
      turn(quat,state.target);options.onRotate?.();
    } else {
      const dist=camera.position.distanceTo(state.target);
      const height=2*dist*Math.tan(THREE.MathUtils.degToRad(camera.fov/2));
      const k=height/Math.max(1,element.clientHeight);
      camera.updateMatrixWorld(true);
      const right=new THREE.Vector3().setFromMatrixColumn(camera.matrixWorld,0);
      const up=new THREE.Vector3().setFromMatrixColumn(camera.matrixWorld,1);
      v.copy(right).multiplyScalar(-dx*k).addScaledVector(up,dy*k);
      camera.position.add(v);state.target.add(v);camera.updateMatrixWorld(true);
    }
    notify();
  }
  function pointerEnd(e){if(drag&&drag.id===e.pointerId)drag=null;try{if(element.hasPointerCapture(e.pointerId))element.releasePointerCapture(e.pointerId);}catch(_){}}
  function lostCapture(e){if(drag&&drag.id===e.pointerId)drag=null;}
  function wheel(e) {
    if (!state.enabled) return;
    e.preventDefault();
    const current=camera.position.distanceTo(state.target);
    if (!(current>0)) return;
    const factor=Math.exp(Math.sign(e.deltaY)*Math.min(Math.abs(e.deltaY),120)*.0015);
    const next=THREE.MathUtils.clamp(current*factor,state.minDistance,state.maxDistance);
    const pt=new THREE.Vector3(ndcOf(e).x,ndcOf(e).y,.5).unproject(camera);
    const direction=pt.sub(camera.position).normalize();
    const forward=state.target.clone().sub(camera.position).normalize();
    const hit=camera.position.clone().addScaledVector(direction,current/Math.max(.2,direction.dot(forward)));
    const amount=1-next/current;
    camera.position.lerp(hit,amount);state.target.lerp(hit,amount);
    camera.updateMatrixWorld(true);
    notify();
  }
  element.style.touchAction='none';
  element.addEventListener('contextmenu',contextMenu);
  element.addEventListener('pointerdown',pointerDown);
  element.addEventListener('pointermove',pointerMove);
  element.addEventListener('pointerup',pointerEnd);
  element.addEventListener('pointercancel',pointerEnd);
  element.addEventListener('lostpointercapture',lostCapture);
  element.addEventListener('wheel',wheel,{passive:false});
  return state;
}
