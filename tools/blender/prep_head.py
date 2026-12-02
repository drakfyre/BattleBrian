# Turn a mirrored head scan into a game head: upright (Z up, face -Y), neck
# base at the origin, shoulders trimmed off, decimated, scaled to metres. GLB out.
#   blender -b -P tools/blender/prep_head.py -- IN.obj OUT.glb up=x,y,z plane=x,y,z c=x,y,z [options]
# options: headh=U (cap top to chin in scan units, default 16.4)  neck=U (cut this far
#   below the top, default 18)  neckw=U (half-width kept below 'jaw', default 5.5)
#   jaw=U (below this, keep only within neckw of the midline, default 13)
#   height=M (cap top to chin in metres, default 0.27)  tris=N (default 40000)
import bpy, bmesh, sys
import numpy as np
from mathutils import Matrix

argv = sys.argv[sys.argv.index("--") + 1:]
src, dst = argv[0], argv[1]
opt = dict(a.split("=", 1) for a in argv[2:])
vec = lambda s: np.array([float(x) for x in s.split(",")])
up = vec(opt["up"]); up /= np.linalg.norm(up)
n = vec(opt["plane"]); n -= (n @ up) * up; n /= np.linalg.norm(n)
c = vec(opt["c"])
fwd = np.cross(up, n)
headh = float(opt.get("headh", 16.4)); neck = float(opt.get("neck", 18))
neckw = float(opt.get("neckw", 5.5)); jaw = float(opt.get("jaw", 13))
scale = float(opt.get("height", 0.27)) / headh
tris = int(opt.get("tris", 40000))

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.obj_import(filepath=src)
ob = [o for o in bpy.context.scene.objects if o.type == 'MESH'][0]
bpy.context.view_layer.objects.active = ob
ob.select_set(True)
# the OBJ importer's axis conversion sits on the object: bake it in, so the
# coordinates match the ones mirror_head.py reported (it does the same)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

me = ob.data
V = np.array([v.co[:] for v in me.vertices])
h = V @ up
top = float(np.percentile(h, 99.9))
d = top - h                      # depth below the top of the cap
s = (V - c) @ n                  # sideways from the midline
f = (V - c) @ fwd
f0 = float(f[d <= jaw].mean())  # head centre front-back

bm = bmesh.new(); bm.from_mesh(me)
bm.verts.ensure_lookup_table()
kill = [bm.verts[i] for i in range(len(V)) if d[i] > neck or (d[i] > jaw and abs(s[i]) > neckw)]
bmesh.ops.delete(bm, geom=kill, context='VERTS')
bm.to_mesh(me); bm.free()

# scan coords -> head coords: X = Brian's left (-n), Y = backwards (-fwd), Z = up; origin = neck cut
R = Matrix((tuple(-n), tuple(-fwd), tuple(up)))          # rows
# origin: on the midline (c is on the plane), at the head's front-back centre, at the neck cut
o = c + (f0) * fwd + ((top - neck) - c @ up) * up
M = Matrix.Diagonal((scale, scale, scale, 1.0)) @ R.to_4x4() @ Matrix.Translation(tuple(-o))
me.transform(M)
me.update()

dec = ob.modifiers.new("dec", 'DECIMATE')
dec.ratio = min(1.0, tris / max(1, len(me.polygons)))
bpy.ops.object.modifier_apply(modifier="dec")
print("tris", len(me.polygons), "height m", round(max(v.co.z for v in me.vertices), 3))

bpy.ops.export_scene.gltf(filepath=dst, use_selection=True, export_format='GLB', export_yup=True)
print("done", dst)
