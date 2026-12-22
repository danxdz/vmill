import { useEffect, useRef, useState } from 'react';
import * as THREE from 'three';
import { OrbitControls } from 'three/examples/jsm/controls/OrbitControls.js';


export function ArmScene({ base, shoulder, elbow, wrist }: { base: number; shoulder: number; elbow: number; wrist: number }) {
  const mountRef = useRef<HTMLDivElement>(null);
  const armRef = useRef<any>({});
  const [canvasSize, setCanvasSize] = useState({ width: 500, height: 400 });
  const [, setLastTap] = useState(0);
  const [clawOpen, setClawOpen] = useState(true);
  const [touchStart, setTouchStart] = useState<{x: number, y: number} | null>(null);
  const [dragging, setDragging] = useState(false);

  // Responsive canvas
  useEffect(() => {
    function handleResize() {
      const w = Math.min(window.innerWidth - 32, 500);
      const h = Math.max(220, Math.min(window.innerHeight * 0.4, 400));
      setCanvasSize({ width: w, height: h });
    }
    handleResize();
    window.addEventListener('resize', handleResize);
    return () => window.removeEventListener('resize', handleResize);
  }, []);

  // Scene setup
  useEffect(() => {
    const scene = new THREE.Scene();
    scene.background = new THREE.Color(0xf5f8fa);
    const camera = new THREE.PerspectiveCamera(45, canvasSize.width / canvasSize.height, 0.1, 2000);
    camera.position.set(400, 300, 600);
    camera.lookAt(0, 100, 0);

    const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: false });
    renderer.setSize(canvasSize.width, canvasSize.height);
    renderer.shadowMap.enabled = true;
    if (mountRef.current) {
      mountRef.current.innerHTML = '';
      mountRef.current.appendChild(renderer.domElement);
    }

    // Lighting
    const light = new THREE.DirectionalLight(0xffffff, 1.1);
    light.position.set(400, 800, 400);
    light.castShadow = true;
    scene.add(light);
    scene.add(new THREE.AmbientLight(0xbfd1e5, 0.6));

    // Floor
    const floor = new THREE.Mesh(
      new THREE.PlaneGeometry(1000, 1000),
      new THREE.MeshPhongMaterial({ color: 0xe0e5e8, side: THREE.DoubleSide })
    );
    floor.rotation.x = -Math.PI / 2;
    floor.position.y = -10;
    floor.receiveShadow = true;
    scene.add(floor);

    // Arm hierarchy
    const baseGroup = new THREE.Group();
    scene.add(baseGroup);
    // Base
    const baseMesh = new THREE.Mesh(
      new THREE.CylinderGeometry(30, 30, 20, 32),
      new THREE.MeshPhongMaterial({ color: 0x4e676b })
    );
    baseMesh.castShadow = true;
    baseMesh.receiveShadow = true;
    baseGroup.add(baseMesh);

    // Shoulder
    const shoulderGroup = new THREE.Group();
    shoulderGroup.position.y = 10;
    baseGroup.add(shoulderGroup);
    const shoulderMesh = new THREE.Mesh(
      new THREE.BoxGeometry(30, 120, 20),
      new THREE.MeshPhongMaterial({ color: 0x9eb5b8 })
    );
    shoulderMesh.position.y = 60;
    shoulderMesh.castShadow = true;
    shoulderGroup.add(shoulderMesh);

    // Elbow
    const elbowGroup = new THREE.Group();
    elbowGroup.position.y = 120;
    shoulderGroup.add(elbowGroup);
    const elbowMesh = new THREE.Mesh(
      new THREE.BoxGeometry(24, 100, 16),
      new THREE.MeshPhongMaterial({ color: 0x9eb5b8 })
    );
    elbowMesh.position.y = 50;
    elbowMesh.castShadow = true;
    elbowGroup.add(elbowMesh);

    // Wrist (gripper base)
    const wristGroup = new THREE.Group();
    wristGroup.position.y = 100;
    elbowGroup.add(wristGroup);
    const wristMesh = new THREE.Mesh(
      new THREE.BoxGeometry(18, 60, 12),
      new THREE.MeshPhongMaterial({ color: 0x9eb5b8 })
    );
    wristMesh.position.y = 30;
    wristMesh.castShadow = true;
    wristGroup.add(wristMesh);

    // Gripper (simple C shape)
    const gripperGeom = new THREE.TorusGeometry(18, 3, 8, 16, clawOpen ? Math.PI * 1.2 : Math.PI * 0.7);
    const gripperMesh = new THREE.Mesh(
      gripperGeom,
      new THREE.MeshPhongMaterial({ color: 0x7a8e92 })
    );
    gripperMesh.position.y = 60;
    gripperMesh.rotation.z = Math.PI / 2;
    wristGroup.add(gripperMesh);

    // Save refs for animation
    armRef.current = { baseGroup, shoulderGroup, elbowGroup, wristGroup, gripperMesh };

    // Controls
    const controls = new OrbitControls(camera, renderer.domElement);
    controls.target.set(0, 100, 0);
    controls.enableDamping = true;
    controls.enablePan = false;
    controls.enableZoom = true;
    controls.update();

    // Touch/gesture handlers
    let lastTouch = 0;
    let dragBase = 0;
    let dragShoulder = 0;
    let pinchStartDist = 0;
    let pinchStartZoom = camera.position.z;

    function getTouchDist(e: TouchEvent) {
      if (e.touches.length < 2) return 0;
      const dx = e.touches[0].clientX - e.touches[1].clientX;
      const dy = e.touches[0].clientY - e.touches[1].clientY;
      return Math.sqrt(dx * dx + dy * dy);
    }

    renderer.domElement.ontouchstart = (e) => {
      if (e.touches.length === 1) {
        setTouchStart({ x: e.touches[0].clientX, y: e.touches[0].clientY });
        setDragging(true);
        dragBase = base;
        dragShoulder = shoulder;
        // Double-tap detection
        const now = Date.now();
        if (now - lastTouch < 350) {
          setClawOpen((open) => !open);
        }
        setLastTap(now);
      } else if (e.touches.length === 2) {
        pinchStartDist = getTouchDist(e);
        pinchStartZoom = camera.position.z;
      }
    };
    renderer.domElement.ontouchmove = (e) => {
      if (e.touches.length === 1 && dragging && touchStart) {
        const dx = e.touches[0].clientX - touchStart.x;
        const dy = e.touches[0].clientY - touchStart.y;
        // Horizontal drag: base, vertical drag: shoulder
        const newBase = Math.max(0, Math.min(200, dragBase + dx / 2));
        const newShoulder = Math.max(0, Math.min(200, dragShoulder - dy / 2));
        armRef.current.onTouchMove && armRef.current.onTouchMove(newBase, newShoulder);
      } else if (e.touches.length === 2) {
        const dist = getTouchDist(e);
        const dz = (pinchStartDist - dist) * 1.2;
        camera.position.z = Math.max(200, Math.min(1200, pinchStartZoom + dz));
        camera.updateProjectionMatrix();
      }
    };
    renderer.domElement.ontouchend = () => {
      setDragging(false);
      setTouchStart(null);
    };

    // Animation loop
    function animate() {
      renderer.render(scene, camera);
      requestAnimationFrame(animate);
    }
    animate();

    // Expose touch move callback
    armRef.current.onTouchMove = null;

    return () => {
      renderer.dispose();
      controls.dispose();
    };
    // eslint-disable-next-line
  }, [canvasSize.width, canvasSize.height, clawOpen]);

  // Update arm pose on prop change
  useEffect(() => {
    const { baseGroup, shoulderGroup, elbowGroup, wristGroup, gripperMesh } = armRef.current;
    if (!baseGroup) return;
    // Map slider values to angles (example mapping)
    baseGroup.rotation.y = ((base - 100) / 100) * Math.PI; // -π to π
    shoulderGroup.rotation.z = ((shoulder - 100) / 100) * (Math.PI / 2); // -π/2 to π/2
    elbowGroup.rotation.z = ((elbow - 100) / 100) * (Math.PI / 2); // -π/2 to π/2
    wristGroup.rotation.z = ((wrist - 100) / 100) * (Math.PI / 2); // -π/2 to π/2
    if (gripperMesh) {
      gripperMesh.geometry.dispose();
      gripperMesh.geometry = new THREE.TorusGeometry(18, 3, 8, 16, clawOpen ? Math.PI * 1.2 : Math.PI * 0.7);
    }
  }, [base, shoulder, elbow, wrist, clawOpen]);

  // Touch move callback for parent
  useEffect(() => {
    armRef.current.onTouchMove = (newBase: number, newShoulder: number) => {
      if (typeof armRef.current.setBase === 'function') armRef.current.setBase(newBase);
      if (typeof armRef.current.setShoulder === 'function') armRef.current.setShoulder(newShoulder);
    };
  }, []);

  return <div ref={mountRef} style={{ width: canvasSize.width, height: canvasSize.height, margin: '0 auto', touchAction: 'none', background: '#f5f8fa', borderRadius: 12, boxShadow: '0 2px 12px #0001' }} />;
}
