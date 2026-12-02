# Open the mirror .blend for looking around: only the mirrored head, textured,
# solid-texture shading, framed in every 3D view.
#   blender brian-head-mirror.blend -P tools/blender/show_head.py
import bpy

def setup():
    for o in bpy.data.objects:
        if o.type == 'MESH':
            o.hide_set(not o.name.startswith("mirror"))
    for win in bpy.context.window_manager.windows:
        for area in win.screen.areas:
            if area.type == 'VIEW_3D':
                sp = area.spaces.active
                sp.shading.type = 'SOLID'
                sp.shading.color_type = 'TEXTURE'
                sp.overlay.show_floor = False
                sp.overlay.show_axis_x = sp.overlay.show_axis_y = False
                region = [r for r in area.regions if r.type == 'WINDOW'][0]
                with bpy.context.temp_override(window=win, area=area, region=region):
                    bpy.ops.object.select_all(action='DESELECT')
                    for o in bpy.data.objects:
                        if o.name.startswith("mirror"):
                            o.select_set(True)
                            bpy.context.view_layer.objects.active = o
                    bpy.ops.view3d.view_selected()
    return None

bpy.app.timers.register(setup, first_interval=0.5)
