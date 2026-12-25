// shigusa: three.js 接続層。three.js に触れるのはこのファイルだけ。
import {
  BufferGeometry, CapsuleGeometry, Color, Float32BufferAttribute, CylinderGeometry, DirectionalLight, Group, Mesh, MeshBasicMaterial, MeshStandardMaterial, PCFShadowMap,
  PerspectiveCamera, PlaneGeometry, PMREMGenerator, Scene, ShadowMaterial, SphereGeometry, TorusGeometry, WebGLRenderer,
  NeutralToneMapping, type Object3D,
} from "three";
import { RoomEnvironment } from "three/addons/environments/RoomEnvironment.js";
import { RoundedBoxGeometry } from "three/addons/geometries/RoundedBoxGeometry.js";
import type { Model, Part, Shape, Vec3 } from "./core.ts";
import { loftMesh } from "./loft.ts";

function geometry(s: Shape): BufferGeometry {
  switch (s.kind) {
    case "box": return new RoundedBoxGeometry(...s.size, 6, s.round);
    case "oval": return new SphereGeometry(1, 48, 24).scale(...s.radii);
    case "cylinder": return new CylinderGeometry(s.top, s.radius, s.height, 48);
    case "capsule": return new CapsuleGeometry(s.radius, Math.max(0, s.height - 2 * s.radius), 12, 32);
    case "loft": {
      const { points, normals, faces } = loftMesh(s.sections, s.square, s.bumps, s.muscles), g = new BufferGeometry();
      g.setAttribute("position", new Float32BufferAttribute(points, 3)).setAttribute("normal", new Float32BufferAttribute(normals, 3)).setIndex(faces);
      return g;
    }
    case "ring": return new TorusGeometry(s.radius, s.tube, 20, 64, (s.arc * Math.PI) / 180).rotateX(Math.PI / 2);
  }
}

/**
 * モデルから three.js の物体を作り、自分の画面に置けるようにする。
 * object の position、rotation、scale は自由に変えてよい。connect() するとモデルに合わせて動き、戻り値の関数で止まる。
 */
export function toObject3D(model: Model): { object: Object3D; connect: () => () => void; dispose: () => void } {
  const updates: (() => void)[] = [], trash: { dispose(): void }[] = [];
  const build = (part: Part): Group => {
    const g = new Group(), { scale: s, pivot, shape } = part;
    if (shape) {
      const { color, finish } = shape;
      const mesh = new Mesh(geometry(shape), new MeshStandardMaterial({ color, metalness: finish.metal, roughness: finish.rough, emissive: finish.glow ? color : "#000000", emissiveIntensity: finish.glow ?? 0 }));
      mesh.position.set(-pivot[0], -pivot[1], -pivot[2]);
      mesh.castShadow = mesh.receiveShadow = true;
      trash.push(mesh.geometry, mesh.material);
      g.add(mesh);
    }
    for (const c of part.children) g.add(build(c));
    updates.push(() => {
      g.position.set(...part.place);
      g.quaternion.set(...part.facing);
      g.scale.set(s.x.value, s.y.value, s.z.value);
    });
    return g;
  };
  const sync = () => { model.solve(); for (const u of updates) u(); };
  const object = new Group().add(build(model.root)); // 外側は利用者が置き場所を決めるための入れ物
  sync();
  return { object, connect: () => { sync(); return model.onFrame(sync); }, dispose: () => trash.forEach((t) => t.dispose()) };
}

export interface Stage {
  resize(w: number, h: number): void;
  look(eye: Vec3, lookAt: Vec3): void;
  /** false の間は描かない。画面の外にあるときに使う。 */ visible(on: boolean): void;
  dispose(): void;
}

/** 暗い画面用の、足もとの明かり。中心から外へ向かって消える円。 */
function pool() {
  const rings = 12, around = 48, points = [0, 0, 0], colors = [1, 0.84, 0.72, 0.34], faces: number[] = [];
  for (let r = 1; r <= rings; r++) for (let i = 0; i < around; i++) {
    const a = (i / around) * 2 * Math.PI, far = (1.2 * r) / rings;
    points.push(Math.sin(a) * far, 0, Math.cos(a) * far);
    colors.push(1, 0.84, 0.72, 0.34 * (0.5 + 0.5 * Math.cos((r / rings) * Math.PI)));
    const here = 1 + (r - 1) * around + i, next = 1 + (r - 1) * around + ((i + 1) % around);
    faces.push(...(r === 1 ? [0, here, next] : [here - around, here, next, here - around, next, next - around]));
  }
  const g = new BufferGeometry().setAttribute("position", new Float32BufferAttribute(points, 3)).setAttribute("color", new Float32BufferAttribute(colors, 4)).setIndex(faces);
  const mesh = new Mesh(g, new MeshBasicMaterial({ vertexColors: true, transparent: true, depthWrite: false, toneMapped: false }));
  mesh.position.y = -0.002;
  mesh.renderOrder = -1; // 影より先に描く
  return mesh;
}

/** 光・影・映り込みを用意して、canvas にモデルを映す。動いたときだけ描く。dark は暗い画面用で、後ろからの光で体の輪郭を縁取り、足もとを明るくする。 */
export function createStage(canvas: HTMLCanvasElement, model: Model, floor: boolean, dark = false): Stage {
  const renderer = new WebGLRenderer({ canvas, alpha: true, antialias: true });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = PCFShadowMap;
  renderer.toneMapping = NeutralToneMapping;
  const scene = new Scene(), camera = new PerspectiveCamera(45, 1, 0.1, 1000);
  let light: { dispose(): void } | null = null;
  const surround = () => {
    const pmrem = new PMREMGenerator(renderer), room = pmrem.fromScene(new RoomEnvironment(), 0.04);
    pmrem.dispose();
    scene.environment = room.texture;
    light = room;
  };
  surround();
  scene.environmentIntensity = 0.6;
  const sun = new DirectionalLight(new Color("#ffffff"), dark ? 1.4 : 2);
  sun.position.set(3, 6, 4);
  sun.castShadow = true;
  sun.shadow.mapSize.set(1024, 1024);
  sun.shadow.normalBias = 0.02;
  sun.shadow.radius = 6;
  scene.add(sun);
  const ground = new Mesh(new PlaneGeometry(40, 40).rotateX(-Math.PI / 2), new ShadowMaterial({ opacity: 0.3 }));
  ground.receiveShadow = true;
  if (floor) scene.add(ground);
  const glow = dark && floor ? pool() : null;
  if (glow) scene.add(glow);
  if (dark) for (const [x, y, z, power] of [[4, 3, -3.5, 3.6], [-4, 3, -3.5, 3.6], [2.5, -3, -2.5, 2.4], [-2.5, -3, -2.5, 2.4]] as const) {
    const rim = new DirectionalLight(new Color(1, 0.76, 0.58), power);
    rim.position.set(x, y, z);
    scene.add(rim);
  }
  const { object, connect, dispose } = toObject3D(model);
  scene.add(object);
  let shown = true;
  const off = connect(), render = () => { if (shown) renderer.render(scene, camera); }, off2 = model.onFrame(render);
  // 描画の準備が端末に捨てられて戻ってきたら、映り込みの絵を作り直す
  const restored = () => { surround(); render(); };
  canvas.addEventListener("webglcontextrestored", restored);
  return {
    resize(w, h) {
      renderer.setSize(w, h, false);
      camera.aspect = w / Math.max(1, h);
      camera.updateProjectionMatrix();
      render();
    },
    look(eye, lookAt) { camera.position.set(...eye); camera.lookAt(...lookAt); render(); },
    visible(on) { shown = on; render(); },
    dispose() {
      canvas.removeEventListener("webglcontextrestored", restored);
      off(); off2(); dispose(); light?.dispose(); sun.dispose();
      ground.geometry.dispose(); ground.material.dispose(); glow?.geometry.dispose(); glow?.material.dispose(); renderer.dispose();
      renderer.forceContextLoss(); // 端末が同時に持てる数には限りがあるので、すぐに返す
    },
  };
}
