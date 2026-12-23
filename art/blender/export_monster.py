ROOT = globals().get("ROOT", "C:/GodotProjects/vr-test")
sc = bpy.data.scenes["Monster"]
for q in bpy.context.window_manager.windows: q.scene = sc
bpy.context.view_layer.update(); obs = [o for o in sc.objects if o.name.startswith("Monster")]
rig = next(o for o in obs if o.type == 'ARMATURE')
rig.animation_data.nla_tracks.clear() if hasattr(rig.animation_data.nla_tracks, "clear") else [rig.animation_data.nla_tracks.remove(t) for t in list(rig.animation_data.nla_tracks)]
cur = rig.animation_data.action
for n in ("dormant", "idle", "walk", "search", "chase", "roar", "attack"):
    t = rig.animation_data.nla_tracks.new(); t.name = n; t.strips.new(n, 0, bpy.data.actions[n]); t.mute = True
rig.animation_data.action = None
for o in sc.objects: o.select_set(o in obs)
w = bpy.context.window_manager.windows[0]
with bpy.context.temp_override(window=w, scene=sc, active_object=rig, selected_objects=obs):
    bpy.ops.export_scene.gltf(filepath=ROOT + "/models/monster/monster.glb", use_selection=True, use_active_scene=True, export_materials='PLACEHOLDER', export_yup=True, export_def_bones=True, export_animations=True,
        export_animation_mode='NLA_TRACKS', export_force_sampling=True, export_optimize_animation_size=True, export_skins=True)
rig.animation_data.action = cur; print("exported")
