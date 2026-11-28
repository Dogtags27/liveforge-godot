// The cast in 3D: each Patch Day character is extruded from its 16x16 pixel sprite in the game's own
// Kenney tile sheet into chunky voxels, standing on a slowly turning stone ring around a glowing crystal.
import * as THREE from "./vendor/three.module.min.js";

const CAST = [
  { tile: 96, name: "Sir Byte", scale: 1.0 },
  { tile: 84, name: "Patchy", scale: 1.0 },
  { tile: 108, name: "Slime", scale: 0.85 },
  { tile: 120, name: "Batty", scale: 0.85, fly: true },
  { tile: 111, name: "Caster", scale: 1.0 },
  { tile: 109, name: "The Warden", scale: 1.35 },
  { tile: 110, name: "Crab boss", scale: 1.15 },
];

function spritePixels(img, tile) {
  const c = document.createElement("canvas");
  c.width = 16; c.height = 16;
  const g = c.getContext("2d");
  g.drawImage(img, (tile % 12) * 16, Math.floor(tile / 12) * 16, 16, 16, 0, 0, 16, 16);
  return g.getImageData(0, 0, 16, 16).data;
}

function voxelModel(img, tile, size) {
  const px = spritePixels(img, tile);
  const cubes = [];
  for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
    const i = (y * 16 + x) * 4;
    if (px[i + 3] < 128) continue;
    cubes.push([x, y, new THREE.Color(px[i] / 255, px[i + 1] / 255, px[i + 2] / 255)]);
  }
  const depth = 3;
  const geo = new THREE.BoxGeometry(size * 0.96, size * 0.96, size * 0.96);
  const mat = new THREE.MeshStandardMaterial({ roughness: 0.8, metalness: 0.05 });
  const mesh = new THREE.InstancedMesh(geo, mat, cubes.length * depth);
  const m = new THREE.Matrix4();
  let n = 0;
  for (const [x, y, col] of cubes) for (let z = 0; z < depth; z++) {
    m.makeTranslation((x - 7.5) * size, (15 - y) * size, (z - 1) * size);
    mesh.setMatrixAt(n, m);
    const shade = z === 1 ? 1 : 0.82;   // the front and back faces a touch darker, for depth
    mesh.setColorAt(n, col.clone().multiplyScalar(shade));
    n++;
  }
  mesh.castShadow = true;
  return mesh;
}

export function startStage(canvas) {
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  renderer.shadowMap.enabled = true;
  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(36, 1, 0.1, 100);
  camera.position.set(0, 6.2, 15.5);
  camera.lookAt(0, 1.6, 0);
  scene.add(new THREE.HemisphereLight(0xbfd4ff, 0x3f2631, 1.1));
  const sun = new THREE.DirectionalLight(0xffe2b0, 1.6);
  sun.position.set(5, 10, 7);
  sun.castShadow = true;
  sun.shadow.mapSize.set(1024, 1024);
  scene.add(sun);
  const glow = new THREE.PointLight(0x2ce8f5, 18, 12, 2);
  glow.position.set(0, 2.2, 0);
  scene.add(glow);

  // Stone ring + floor.
  const ring = new THREE.Group();
  scene.add(ring);
  const floor = new THREE.Mesh(new THREE.CylinderGeometry(7.2, 7.6, 0.6, 48), new THREE.MeshStandardMaterial({ color: 0x8b9bb4, roughness: 0.95 }));
  floor.position.y = -0.3; floor.receiveShadow = true; ring.add(floor);
  const rim = new THREE.Mesh(new THREE.TorusGeometry(7.25, 0.18, 8, 64), new THREE.MeshStandardMaterial({ color: 0xfeae34, emissive: 0x3a2400, roughness: 0.6 }));
  rim.rotation.x = Math.PI / 2; ring.add(rim);
  // The crystal.
  const crystal = new THREE.Mesh(new THREE.OctahedronGeometry(0.9, 0), new THREE.MeshStandardMaterial({ color: 0x2ce8f5, emissive: 0x0a5f69, roughness: 0.2, metalness: 0.1, flatShading: true }));
  crystal.position.y = 2.1; crystal.scale.y = 1.4; scene.add(crystal);

  const actors = [];
  const img = new Image();
  img.onload = () => {
    CAST.forEach((c, i) => {
      const a = (i / CAST.length) * Math.PI * 2;
      const model = voxelModel(img, c.tile, 0.16 * c.scale);
      const holder = new THREE.Group();
      holder.position.set(Math.sin(a) * 4.9, 0, Math.cos(a) * 4.9);
      holder.rotation.y = a;   // face outwards, toward the camera as they pass
      holder.add(model);
      ring.add(holder);
      actors.push({ holder, model, fly: !!c.fly, phase: i * 1.3 });
    });
  };
  img.src = "tiles.png";

  // Drag to spin; it eases back to a slow turn.
  let spin = 0.18, drag = null;
  canvas.addEventListener("pointerdown", (e) => { drag = e.clientX; canvas.setPointerCapture(e.pointerId); });
  canvas.addEventListener("pointermove", (e) => { if (drag !== null) { spin = (e.clientX - drag) * 0.25; drag = e.clientX; } });
  const end = () => { drag = null; };
  canvas.addEventListener("pointerup", end);
  canvas.addEventListener("pointercancel", end);

  function resize() {
    const w = canvas.clientWidth, h = canvas.clientHeight;
    if (canvas.width !== Math.floor(w * renderer.getPixelRatio()) || canvas.height !== Math.floor(h * renderer.getPixelRatio())) {
      renderer.setSize(w, h, false);
      camera.aspect = w / Math.max(1, h);
      camera.updateProjectionMatrix();
    }
  }
  const clock = new THREE.Clock();
  function frame() {
    const dt = Math.min(clock.getDelta(), 0.05), t = clock.elapsedTime;
    if (drag === null) spin += (0.18 - spin) * Math.min(1, dt * 1.5);
    ring.rotation.y += spin * dt;
    crystal.rotation.y += dt * 1.2;
    crystal.position.y = 2.1 + Math.sin(t * 2) * 0.15;
    glow.intensity = 16 + Math.sin(t * 3) * 4;
    for (const a of actors) {
      a.model.position.y = a.fly ? 1.2 + Math.sin(t * 3 + a.phase) * 0.35 : Math.abs(Math.sin(t * 2.4 + a.phase)) * 0.18;
    }
    resize();
    renderer.render(scene, camera);
  }
  renderer.setAnimationLoop(() => { if (!document.hidden) frame(); });
}
