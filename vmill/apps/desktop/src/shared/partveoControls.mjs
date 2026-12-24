// Free CAD-style camera controls shared by every 3D view (Drawing 3D panel, Render, Scan).
//   left drag            turn freely (no locked axis, over the top and underneath) around the point you
//                        pressed on — or the view centre when you press on empty space
//   Alt + left drag      roll around the line of sight
//   right / middle drag, Shift + left drag   pan
//   wheel                zoom toward the cursor
// API kept compatible with the viewers: target, minDistance, maxDistance, enabled, update(), setCamera(),
// addEventListener('change', fn); `pick(ndc)` may return the 3D point under the cursor.
import * as THREE from 'three';

export function freeControls(camera, el, options = {}) {
  let cam = camera;const abort=new AbortController();const on=(type,fn,options={})=>el.addEventListener(type,fn,{...options,signal:abort.signal});
  const listeners = [];
  let zoomRemaining=0,lastUpdate=performance.now();const zoomCursor=new THREE.Vector2();
  const c = {
    target: new THREE.Vector3(), minDistance: 0.01, maxDistance: 1e6, enabled: true,
    rotateSpeed: 0.009, pick: options.pick || null, onRotate: options.onRotate || null,
    update(delta) {
      const now=performance.now(),dt=Math.max(0,Math.min(.05,delta??(now-lastUpdate)/1000));lastUpdate=now;
      if(!c.enabled)zoomRemaining=0;
      const moving=Math.abs(zoomRemaining)>0;
      if(moving){const step=Math.abs(zoomRemaining)<1e-5?zoomRemaining:zoomRemaining*(1-Math.exp(-dt/.065));zoomRemaining-=step;zoom(step,zoomCursor);}
      cam.lookAt(c.target);cam.updateMatrixWorld(true);return moving;
    },
    dispose(){abort.abort();listeners.length=0;mode=null;zoomRemaining=0;},handleResize(){},
    setCamera(next) { cam = next;zoomRemaining=0;lastUpdate=performance.now(); },
    addEventListener(type, fn) { if (type === 'change') listeners.push(fn); },
  };
  const changed = () => listeners.forEach(fn => fn());
  let mode = null, last = null, pivot = new THREE.Vector3();
  const q = new THREE.Quaternion(), v = new THREE.Vector3(), axis = new THREE.Vector3();

  function ndcOf(e) {
    const r = el.getBoundingClientRect();
    return new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1, -((e.clientY - r.top) / r.height) * 2 + 1);
  }
  function turn(quat, about) {
    v.subVectors(cam.position, about).applyQuaternion(quat); cam.position.copy(about).add(v);
    v.subVectors(c.target, about).applyQuaternion(quat); c.target.copy(about).add(v);
    cam.up.applyQuaternion(quat);
    cam.lookAt(c.target);
    cam.updateMatrixWorld(true);
  }
  el.style.touchAction = 'none';
  on('contextmenu', e => e.preventDefault());
  on('pointerdown', e => {
    if (!c.enabled) return;
    zoomRemaining=0;
    mode = e.button === 0 && !e.shiftKey ? (e.altKey ? 'roll' : 'rotate') : 'pan';
    last = [e.clientX, e.clientY];
    pivot.copy(c.target);
    if (mode === 'rotate' && c.pick) {
      const hit = c.pick(ndcOf(e), cam);
      if (hit) pivot.copy(hit);
    }
    el.setPointerCapture(e.pointerId);
  });
  on('pointerup', e => { mode = null; try { el.releasePointerCapture(e.pointerId); } catch (_) {} });
  on('pointermove', e => {
    if (!mode || !c.enabled) return;
    const dx = e.clientX - last[0], dy = e.clientY - last[1];
    last = [e.clientX, e.clientY];
    if (!dx && !dy) return;
    if (mode === 'rotate') {
      // axis perpendicular to the drag on screen, as a world direction: the part follows the mouse
      axis.set(dy, dx, 0).normalize().applyQuaternion(cam.quaternion);
      q.setFromAxisAngle(axis, -Math.hypot(dx, dy) * c.rotateSpeed);
      turn(q, pivot);
      c.onRotate?.();
    } else if (mode === 'roll') {
      v.subVectors(c.target, cam.position).normalize();
      q.setFromAxisAngle(v, dx * c.rotateSpeed);
      turn(q, c.target);
      c.onRotate?.();
    } else {
      const dist = cam.position.distanceTo(c.target);
      const height = cam.isOrthographicCamera ? (cam.top - cam.bottom) / cam.zoom : 2 * dist * Math.tan(THREE.MathUtils.degToRad(cam.fov / 2));
      const k = height / (el.clientHeight || 300);
      const right = new THREE.Vector3().setFromMatrixColumn(cam.matrix, 0);
      const up = new THREE.Vector3().setFromMatrixColumn(cam.matrix, 1);
      v.copy(right).multiplyScalar(-dx * k).addScaledVector(up, dy * k);
      cam.position.add(v); c.target.add(v);
      cam.updateMatrixWorld(true);
    }
    changed();
  });
  // Apply a fraction of the accumulated logarithmic zoom on each render frame.
  // The target-plane point under the cursor stays fixed in both projections.
  function zoom(logScale,n) {
    const ndc = new THREE.Vector3(n.x,n.y,0.5),f=Math.exp(logScale);
    const dist = cam.position.distanceTo(c.target);
    if (cam.isOrthographicCamera) {
      const point = ndc.unproject(cam), normal = cam.position.clone().sub(c.target).normalize();
      const hit = point.addScaledVector(normal, c.target.clone().sub(point).dot(normal));
      const next = Math.max(.03, Math.min(100, cam.zoom / f)), shift = hit.sub(c.target).multiplyScalar(1 - cam.zoom / next);
      cam.position.add(shift); c.target.add(shift); cam.zoom = next; cam.updateProjectionMatrix();
    } else if(dist>1e-10) {
      const nd = Math.min(c.maxDistance, Math.max(c.minDistance, dist * f));
      const p = ndc.unproject(cam).sub(cam.position).normalize();
      const fwd = new THREE.Vector3().subVectors(c.target, cam.position).normalize();
      const hit = cam.position.clone().addScaledVector(p, dist / Math.max(0.2, p.dot(fwd)));
      const s = 1 - nd / dist;
      cam.position.lerp(hit, s); c.target.lerp(hit, s);
    }
    cam.updateMatrixWorld(true);changed();
  }
  on('wheel', e => {
    e.preventDefault();
    if (!c.enabled) return;
    const pixels=e.deltaY*(e.deltaMode===1?40:e.deltaMode===2?(el.clientHeight||600):1);
    if(!Number.isFinite(pixels))return;
    // One ordinary wheel notch is about 7%, spread over several frames.
    zoomRemaining=THREE.MathUtils.clamp(zoomRemaining+THREE.MathUtils.clamp(pixels,-120,120)*.00055,-.7,.7);
    zoomCursor.copy(ndcOf(e));
  }, { passive: false });
  return c;
}

// pick helper: first hit on the given objects (meshes or points) under the cursor
export function picker(objects, pointsThreshold = 0.2) {
  const ray = new THREE.Raycaster();
  return (ndc, cam) => {
    ray.setFromCamera(ndc, cam);
    ray.params.Points.threshold = typeof pointsThreshold === 'function' ? pointsThreshold() : pointsThreshold;
    const hits = ray.intersectObjects(objects().filter(o => o && o.visible), true);
    return hits.length ? hits[0].point.clone() : null;
  };
}
