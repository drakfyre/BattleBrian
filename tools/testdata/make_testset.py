# Headless: blender-5.2 -b -P make_testset.py -- OUTDIR
# Renders a textured statue-ish object from rings of cameras, for pipeline tests.
import bpy, math, sys, os
out = sys.argv[sys.argv.index("--")+1]
os.makedirs(out, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
bpy.ops.mesh.primitive_monkey_add(size=1.2, location=(0,0,1.0))
m = bpy.context.object
m.modifiers.new("s","SUBSURF").levels = 2
bpy.ops.mesh.primitive_cylinder_add(radius=0.35, depth=1.0, location=(0,0,0.3))
bpy.ops.mesh.primitive_plane_add(size=4)
def tex_mat(name, scale, c1, c2):
    mat = bpy.data.materials.new(name); mat.use_nodes = True
    nt = mat.node_tree; bsdf = next(n for n in nt.nodes if n.type=="BSDF_PRINCIPLED")
    noise = nt.nodes.new("ShaderNodeTexNoise"); noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = 15
    noise.inputs["Roughness"].default_value = 0.7
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = c1; ramp.color_ramp.elements[1].color = c2
    # Tight ramp = crisp, high-contrast blotches (photogrammetry needs texture)
    ramp.color_ramp.elements[0].position = 0.47; ramp.color_ramp.elements[1].position = 0.53
    nt.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    return mat
for o, mat in zip(bpy.data.objects, [tex_mat("a",8,(0.9,0.2,0.4,1),(1,0.9,0.6,1)),
                                     tex_mat("b",14,(0.1,0.3,0.8,1),(0.9,0.9,0.9,1)),
                                     tex_mat("c",20,(0.2,0.2,0.2,1),(0.8,0.7,0.5,1))]):
    o.data.materials.append(mat)
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
w.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.5
bpy.ops.object.light_add(type="SUN", location=(3,-3,5)); bpy.context.object.data.energy = 2
try: sc.render.engine = "CYCLES"
except TypeError: pass
sc.cycles.samples = 16; sc.cycles.device = "CPU"
sc.render.resolution_x, sc.render.resolution_y = 960, 720
cam_data = bpy.data.cameras.new("cam"); cam_data.lens = 35
cam = bpy.data.objects.new("cam", cam_data); sc.collection.objects.link(cam); sc.camera = cam
tgt = bpy.data.objects.new("tgt", None); tgt.location = (0,0,0.8); sc.collection.objects.link(tgt)
c = cam.constraints.new("TRACK_TO"); c.target = tgt
i = 0
for h, n in ((0.6, 14), (1.8, 12)):
    for k in range(n):
        a = 2*math.pi*k/n + h
        cam.location = (3.2*math.cos(a), 3.2*math.sin(a), h)
        sc.render.filepath = os.path.join(out, f"img_{i:03d}.jpg")
        sc.render.image_settings.file_format = "JPEG"
        bpy.ops.render.render(write_still=True); i += 1
print("RENDERED", i)
