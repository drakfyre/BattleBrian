# Mirror the better half of a scanned head across its own symmetry plane.
#   blender -b -P tools/blender/mirror_head.py -- IN.obj OUTDIR [options]
# options (key=value):
#   up=x,y,z      head's up direction in the scan's coordinates (default: guessed, see below)
#   crop=H        keep only what is within H (model units) below the top of the head
#   radius=R      ...and within R of the vertical line through the top of the head
#   keep=pos|neg|both   which side of the fitted plane to mirror (default both)
#   preview=only  just render the (cropped) original, to choose up/crop/radius
#   side=x,y,z    start the plane fit from this left-right direction only
#   fitcrop=H     fit the plane on the top H units only
#   plane=x,y,z   use this plane normal instead of the fitted one
#   nose=A,B      slide the plane through the nose tip (most forward point A..B below the top)
#   yaw=DEG, shift=D   turn / slide the plane by hand
# Brian 2026-12-01 head (RealityScan, video): up=0.13,-0.99,0 crop=20 radius=13
#   side=-0.450,-0.059,-0.890 plane=-0.4765,-0.0626,-0.8769 nose=6,11 keep=pos
#   (blind fit picked front-back; head-only fit swung 25 deg; whole-bust angle + nose centring worked)
# The symmetry plane is fitted automatically (symmetric ICP, started from the
# principal axes, then made vertical). Previews: front/back/sides/3-4 views.
import bpy, bmesh, sys, os
import numpy as np
from mathutils import Vector, Matrix, kdtree

argv = sys.argv[sys.argv.index("--") + 1:]
src, out = argv[0], argv[1]
opt = dict(a.split("=", 1) for a in argv[2:])
os.makedirs(out, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.obj_import(filepath=src)
obj = [o for o in bpy.context.scene.objects if o.type == 'MESH'][0]
bpy.context.view_layer.objects.active = obj
obj.select_set(True)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

# --- biggest connected piece only ---
bpy.ops.object.mode_set(mode='EDIT')
bpy.ops.mesh.separate(type='LOOSE')
bpy.ops.object.mode_set(mode='OBJECT')
parts = sorted([o for o in bpy.context.scene.objects if o.type == 'MESH'],
               key=lambda o: len(o.data.vertices), reverse=True)
head = parts[0]
for o in parts[1:]:
    bpy.data.objects.remove(o, do_unlink=True)
head.name = "head"

V = np.array([v.co[:] for v in head.data.vertices])
size = float(np.linalg.norm(V.max(0) - V.min(0)))

up = np.array([float(x) for x in opt["up"].split(",")]) if "up" in opt else np.array([0.0, 0.0, 1.0])
up /= np.linalg.norm(up)
h = V @ up
top_i = int(np.argmax(h))
# robust top: 99.9th percentile height, axis through the mean of the top 0.5% points
top = float(np.percentile(h, 99.9))
topP = V[h >= np.percentile(h, 99.5)].mean(0)

def crop_mesh(ob):
    if "crop" not in opt and "radius" not in opt:
        return
    H = float(opt.get("crop", 1e9)); R = float(opt.get("radius", 1e9))
    bm = bmesh.new(); bm.from_mesh(ob.data)
    kill = []
    for v in bm.verts:
        p = np.array(v.co[:])
        hh = p @ up
        lat = (p - topP) - ((p - topP) @ up) * up
        if hh < top - H or np.linalg.norm(lat) > R:
            kill.append(v)
    bmesh.ops.delete(bm, geom=kill, context='VERTS')
    bm.to_mesh(ob.data); bm.free(); ob.data.update()

crop_mesh(head)
V = np.array([v.co[:] for v in head.data.vertices])
print("kept verts:", len(V), "size", round(size, 2), "top", round(top, 2), "up", np.round(up, 3))

# --- symmetry plane, constrained to contain 'up' ---
rng = np.random.default_rng(1)
# fit on the top 'fitcrop' units only (head without shoulders), if given
F = V[(V @ up) >= top - float(opt["fitcrop"])] if "fitcrop" in opt else V
S = F[rng.choice(len(F), min(20000, len(F)), replace=False)]
kd = kdtree.KDTree(len(V))
for i, v in enumerate(V):
    kd.insert(v, i)
kd.balance()

def reflect(P, c, n):
    return P - 2 * ((P - c) @ n)[:, None] * n[None, :]

def fit(n, c, iters=40):
    for _ in range(iters):
        R = reflect(S, c, n)
        Q = np.array([kd.find(r)[0][:] for r in R])
        dist = np.linalg.norm(Q - R, axis=1)
        ok = dist <= np.percentile(dist, 70)
        P, Qk = S[ok], Q[ok]
        D = (P - Qk) * np.sign((P - Qk) @ n)[:, None]
        n2 = D.sum(0)
        n2 -= (n2 @ up) * up            # keep the plane vertical
        n = n2 / np.linalg.norm(n2)
        c = ((P + Qk) / 2).mean(0)
    R = reflect(S, c, n)
    Q = np.array([kd.find(r)[0][:] for r in R])
    return n, c, float(np.median(np.linalg.norm(Q - R, axis=1)))

c0 = V.mean(0)
best = None
if "side" in opt:
    # start from a given left-right direction only (a head can look nearly
    # front-back symmetric too, so the blind search may pick the wrong plane)
    s0 = np.array([float(x) for x in opt["side"].split(",")])
    s0 -= (s0 @ up) * up
    n, c, err = fit(s0 / np.linalg.norm(s0), c0.copy())
    print("start side", "err", round(err, 4))
    best = (n, c, err)
for ang in (np.radians(np.arange(0, 180, 30)) if best is None else []):
    # start directions spread around the horizontal circle
    a = np.cross(up, [1.0, 0, 0]); a = a if np.linalg.norm(a) > 0.1 else np.cross(up, [0, 1.0, 0])
    a /= np.linalg.norm(a); b = np.cross(up, a)
    n0 = np.cos(ang) * a + np.sin(ang) * b
    n, c, err = fit(n0, c0.copy())
    print("start", int(np.degrees(ang)), "err", round(err, 4))
    if best is None or err < best[2]:
        best = (n, c, err)
n, c, err = best
if "yaw" in opt:     # turn the plane about the up axis, degrees
    a = np.radians(float(opt["yaw"]))
    n = np.cos(a) * n + np.sin(a) * np.cross(up, n)
if "plane" in opt:   # use a given plane normal instead of the fitted one: x,y,z
    n = np.array([float(x) for x in opt["plane"].split(",")]); n -= (n @ up) * up; n /= np.linalg.norm(n)
if "nose" in opt:    # nose=A,B: slide the plane through the nose tip, the most forward
    a, b = (float(x) for x in opt["nose"].split(","))   # point between A and B units below the top
    f = np.cross(up, n)
    band = V[((V @ up) <= top - a) & ((V @ up) >= top - b)]
    near = band[np.abs((band - c) @ n) < 3.0]           # stay near the current plane
    tip = near[np.argsort(near @ f)[-30:]].mean(0)
    print("nose tip", np.round(tip, 3), "offset from plane", round(float((tip - c) @ n), 3))
    c = c + ((tip - c) @ n) * n
if "shift" in opt:   # slide the plane along its normal, model units
    c = c + float(opt["shift"]) * n
fwd = np.cross(up, n)
print("plane n", np.round(n, 4), "c", np.round(c, 3), "median mirror error", round(err, 4))

def make_mirrored(sign, name):
    me = head.data.copy()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    bm = bmesh.new(); bm.from_mesh(me)
    nn = Vector(n * sign); cc = Vector(c)
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=cc, plane_no=nn, clear_inner=True)
    dup = bmesh.ops.duplicate(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:])
    nv = [g for g in dup["geom"] if isinstance(g, bmesh.types.BMVert)]
    nf = [g for g in dup["geom"] if isinstance(g, bmesh.types.BMFace)]
    M = Matrix.Identity(3) - 2 * Matrix([[n[i] * n[j] for j in range(3)] for i in range(3)])
    for v in nv:
        v.co = M @ (v.co - cc) + cc
    bmesh.ops.reverse_faces(bm, faces=nf)
    seam = [v for v in bm.verts if abs((v.co - cc).dot(nn)) < size * 1e-3]
    bmesh.ops.remove_doubles(bm, verts=seam, dist=size * 1e-3)
    bm.to_mesh(me); bm.free(); me.update()
    return ob

variants = {"original": head}
if opt.get("preview") != "only":
    k = opt.get("keep", "both")
    if k in ("pos", "both"):
        variants["mirror_pos"] = make_mirrored(1, "mirror_pos")
    if k in ("neg", "both"):
        variants["mirror_neg"] = make_mirrored(-1, "mirror_neg")

# --- previews ---
sc = bpy.context.scene
sc.render.engine = 'BLENDER_WORKBENCH'
sc.display.shading.light = 'STUDIO'
sc.display.shading.color_type = 'TEXTURE'
sc.render.resolution_x = sc.render.resolution_y = 600
sc.world = bpy.data.worlds.new("w")
camd = bpy.data.cameras.new("cam"); camd.type = 'ORTHO'
ext = np.linalg.norm(V.max(0) - V.min(0))
camd.ortho_scale = ext * 0.8
camd.clip_end = ext * 20
cam = bpy.data.objects.new("cam", camd); sc.collection.objects.link(cam); sc.camera = cam
ctr = Vector(V.mean(0))
views = {"f1": fwd, "f2": -fwd, "sideP": n, "sideN": -n,
         "34P": (fwd + n) / np.sqrt(2), "34N": (fwd - n) / np.sqrt(2)}
for name, ob in variants.items():
    for o in variants.values():
        o.hide_render = (o is not ob)
    for vn, d in views.items():
        zc = Vector(d).normalized(); xc = Vector(up).cross(zc).normalized(); yc = zc.cross(xc)
        cam.matrix_world = Matrix((xc, yc, zc)).transposed().to_4x4()
        cam.location = ctr + zc * ext * 3
        sc.render.filepath = os.path.join(out, f"preview_{name}_{vn}.png")
        bpy.ops.render.render(write_still=True)
for o in variants.values():
    o.hide_render = False

for name, ob in variants.items():
    if name == "original":
        continue
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True); bpy.context.view_layer.objects.active = ob
    bpy.ops.wm.obj_export(filepath=os.path.join(out, f"brian-head_{name}.obj"), export_selected_objects=True,
                          path_mode='COPY', export_materials=True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(out, f"brian-head_{name}.glb"), use_selection=True, export_format='GLB')
if opt.get("preview") != "only":
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, "brian-head-mirror.blend"))
print("done")
