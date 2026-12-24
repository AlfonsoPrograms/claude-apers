import sys
ROOT = globals().get("ROOT", "C:/GodotProjects/vr-test")
sc = bpy.data.scenes["Gorilla"]
for q in bpy.context.window_manager.windows: q.scene = sc
bpy.context.view_layer.update()
names = ["Head", "Jaw", "Eyes", "Torso", "Butt", "UpperArm", "Forearm", "HandL", "HandR", "RigHandL", "RigHandR"]
obs = [next(o for o in sc.objects if o.name.split(".")[0] == n) for n in names]
keep = [o.location.copy() for o in obs]
for o in sc.objects: o.select_set(o in obs)
for o in obs: o.location = (0, 0, 0)
w = bpy.context.window_manager.windows[0]
with bpy.context.temp_override(window=w, scene=sc, active_object=obs[0], selected_objects=obs):
    bpy.ops.export_scene.gltf(filepath=ROOT + "/models/gorilla/gorilla.glb", use_selection=True, use_active_scene=True, export_materials='NONE', export_animations=False, export_skins=True, export_yup=True, export_tangents=False)
for o, k in zip(obs, keep): o.location = k
print("exported")
