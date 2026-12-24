"""Shared helpers for building Party Apers characters inside Blender.
Positions are written in Godot axes (x right, y up, z back) and converted here."""
import bpy, bmesh, math, os
import numpy as np
from mathutils import Matrix, Vector, Euler

def b(p):            # Godot -> Blender
    return Vector((p[0], -p[2], p[1]))

def new_scene(name):
    old = bpy.data.scenes.get(name)
    sc = bpy.data.scenes.new(name)
    if old:
        for o in list(old.objects):
            bpy.data.objects.remove(o, do_unlink=True)
        for w in bpy.context.window_manager.windows:
            if w.scene == old: w.scene = sc
        bpy.data.scenes.remove(old)
        sc.name = name
    for w in bpy.context.window_manager.windows: w.scene = sc
    for blk in (bpy.data.meshes, bpy.data.armatures, bpy.data.actions):
        for d in [d for d in blk if d.users == 0 and d.get("ape")]: blk.remove(d)
    return sc

class Clay:
    """Blobs that are fused into one skin, plus hard bits that stay crisp."""
    def __init__(self): self.soft = bmesh.new(); self.hard = bmesh.new()
    def ell(self, pos, size, rot=(0, 0, 0), hard=False, seg=16):
        m = Matrix.Translation(b(pos)) @ _rot(rot) @ Matrix.Diagonal((size[0], size[2], size[1], 1))
        bmesh.ops.create_uvsphere(self.hard if hard else self.soft, u_segments=seg, v_segments=max(seg // 2, 4), radius=.5, matrix=m)
    def limb(self, a, c, ra, rc, hard=False, seg=12, flat=1.0, caps=True):
        A, C = b(a), b(c); d = C - A
        q = d.to_track_quat('Z', 'Y').to_matrix().to_4x4()
        m = Matrix.Translation((A + C) / 2) @ q @ Matrix.Diagonal((1, flat, 1, 1))
        bm = self.hard if hard else self.soft
        bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=ra, radius2=max(rc, 1e-4), depth=d.length, matrix=m)
        if caps and not hard:
            for p, r in ((a, ra), (c, rc)):
                if r > .004: self.ell(p, (2 * r,) * 3, seg=12)
    def chain(self, pts, radii, **k):
        for i in range(len(pts) - 1): self.limb(pts[i], pts[i + 1], radii[i], radii[i + 1], **k)
    def box(self, pos, size, rot=(0, 0, 0), taper=1.0):
        m = Matrix.Translation(b(pos)) @ _rot(rot) @ Matrix.Diagonal((size[0], size[2], size[1], 1))
        r = bmesh.ops.create_cube(self.hard, size=1.0)
        for v in r['verts']:
            if v.co.z < 0: v.co.x *= taper; v.co.y *= taper
            v.co = m @ v.co
    def mesh(self, voxel, tris, smooth=2, carve=(), sym=True):
        """returns a bmesh: fused, smoothed, carved, reduced to about `tris` triangles, hard bits added"""
        me = bpy.data.meshes.new("clay"); self.soft.to_mesh(me)
        ob = bpy.data.objects.new("clay", me); bpy.context.scene.collection.objects.link(ob)
        r = ob.modifiers.new("r", 'REMESH'); r.mode = 'VOXEL'; r.voxel_size = voxel
        if smooth:
            s = ob.modifiers.new("s", 'SMOOTH'); s.factor = .5; s.iterations = smooth
        cutters = []
        for (p, size) in carve:
            c = Clay(); c.ell(p, size, seg=14); cm = bpy.data.meshes.new("cut"); c.soft.to_mesh(cm)
            co = bpy.data.objects.new("cut", cm); bpy.context.scene.collection.objects.link(co); cutters.append(co)
            bo = ob.modifiers.new("b", 'BOOLEAN'); bo.operation = 'DIFFERENCE'; bo.solver = 'EXACT'; bo.object = co
        ev = _apply(ob); n = sum(len(p.vertices) - 2 for p in ev.polygons)
        ob.modifiers.clear(); ob.data = ev
        d = ob.modifiers.new("d", 'DECIMATE'); d.ratio = min(1, tris / n); d.use_symmetry = sym; d.symmetry_axis = 'X'; d.use_collapse_triangulate = True
        ev2 = _apply(ob)
        out = bmesh.new(); out.from_mesh(ev2); 
        bmesh.ops.triangulate(out, faces=out.faces[:])
        for f in out.faces: f.smooth = True
        n0 = len(out.faces)
        hm = bpy.data.meshes.new("hard"); self.hard.to_mesh(hm); out.from_mesh(hm)
        out.faces.ensure_lookup_table()
        lay = out.faces.layers.int.new("hard")
        for f in out.faces[n0:]: f[lay] = 1; f.smooth = False
        bmesh.ops.triangulate(out, faces=out.faces[:])
        bmesh.ops.recalc_face_normals(out, faces=out.faces[:])
        for o in [ob] + cutters:
            bpy.data.objects.remove(o, do_unlink=True)
        for x in (me, ev, ev2, hm): bpy.data.meshes.remove(x)
        return out

def _rot(r): return Euler((r[0], -r[2], r[1])).to_matrix().to_4x4()

def _apply(ob):
    bpy.context.view_layer.update()
    return bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))

def ops_ctx(ob):
    w = bpy.context.window_manager.windows[0]
    a = next((a for a in w.screen.areas if a.type == 'VIEW_3D'), w.screen.areas[0])
    rg = next(r for r in a.regions if r.type == 'WINDOW')
    return bpy.context.temp_override(window=w, area=a, region=rg, active_object=ob, object=ob, selected_objects=[ob], selected_editable_objects=[ob])

def join_parts(parts, name):
    """parts: {name: bmesh} -> one mesh object with an int face layer telling which part each face is"""
    bm = bmesh.new(); names = list(parts)
    lay = bm.faces.layers.int.new("part"); bm.faces.layers.int.new("hard")
    for i, k in enumerate(names):
        t = bpy.data.meshes.new("t"); parts[k].to_mesh(t); n = len(bm.faces); bm.from_mesh(t); bm.faces.ensure_lookup_table()
        lay = bm.faces.layers.int["part"]
        for f in bm.faces[n:]: f[lay] = i
        bpy.data.meshes.remove(t)
    me = bpy.data.meshes.new(name); me["ape"] = 1; bm.to_mesh(me); me.validate(clean_customdata=False)
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    return ob, names

def unwrap(ob, angle=62, margin=.008):
    vl = bpy.context.view_layer; vl.update()
    for o in [o for o in vl.objects if o]: o.select_set(False)
    ob.select_set(True); vl.objects.active = ob
    with ops_ctx(ob):
        bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
        bpy.ops.uv.smart_project(angle_limit=math.radians(angle), island_margin=margin, area_weight=0, correct_aspect=True, scale_to_bounds=False)
        bpy.ops.object.mode_set(mode='OBJECT')

def paint(ob, names, size, colour, path, seed=7):
    """colour(part, P, N, hard, rnd) -> (n,4). P, N in Godot axes. Every texel is painted from its 3D position."""
    me = ob.data; me.calc_loop_triangles(); T = me.loop_triangles; n = len(T)
    li = np.empty(n * 3, int); T.foreach_get("loops", li); vi = np.empty(n * 3, int); T.foreach_get("vertices", vi)
    pi = np.empty(n, int); T.foreach_get("polygon_index", pi)
    uv = np.empty(len(me.loops) * 2); me.uv_layers.active.data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)[li].reshape(n, 3, 2) * size
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    no = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("normal", no); no = no.reshape(-1, 3)
    g = lambda a: np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1)
    co = g(co)[vi].reshape(n, 3, 3); no = g(no)[vi].reshape(n, 3, 3)
    part = np.array([d.value for d in me.attributes["part"].data])[pi]; hard = np.array([d.value for d in me.attributes["hard"].data])[pi]
    tri = np.full((size, size), -1); best = np.full((size, size), 1e9); W = np.zeros((size, size, 3))
    for t in range(n):
        a, bb, c = uv[t]; lo = np.floor(uv[t].min(0) - 2).astype(int).clip(0, size - 1); hi = np.ceil(uv[t].max(0) + 2).astype(int).clip(1, size)
        X, Y = np.meshgrid(np.arange(lo[0], hi[0]) + .5, np.arange(lo[1], hi[1]) + .5)
        d = (bb[1] - c[1]) * (a[0] - c[0]) + (c[0] - bb[0]) * (a[1] - c[1])
        if abs(d) < 1e-9: continue
        w0 = ((bb[1] - c[1]) * (X - c[0]) + (c[0] - bb[0]) * (Y - c[1])) / d
        w1 = ((c[1] - a[1]) * (X - c[0]) + (a[0] - c[0]) * (Y - c[1])) / d; w = np.stack([w0, w1, 1 - w0 - w1], -1)
        wc = w.clip(0, 1); wc /= wc.sum(-1, keepdims=True); q = wc @ uv[t]; out = np.hypot(q[..., 0] - X, q[..., 1] - Y)
        s = np.s_[lo[1]:hi[1], lo[0]:hi[0]]; m = (out < best[s]) & (out < 2.2)
        best[s][m] = out[m]; tri[s][m] = t; W[s][m] = wc[m]
    img = np.zeros((size, size, 4)); img[..., 3] = 1
    rnd = np.random.default_rng(seed).random((size, size)); ok = tri >= 0
    P = np.einsum('hwk,hwkc->hwc', W, co[tri]); N = np.einsum('hwk,hwkc->hwc', W, no[tri])
    for i, k in enumerate(names):
        for h in (0, 1, 2):
            m = ok & (part[tri] == i) & (hard[tri] == h)
            if m.any(): img[m] = colour(k, P[m], N[m], h, rnd[m])
    im = bpy.data.images.get(os.path.basename(path)) or bpy.data.images.new(os.path.basename(path), size, size, alpha=True)
    im.alpha_mode = 'CHANNEL_PACKED'; im.pixels.foreach_set(img.astype(np.float32).ravel()); im.update()
    im.filepath_raw = path; im.file_format = 'PNG'; im.save(); im.pack()
    ar = 0.
    e = uv; tex_area = .5 * abs((e[:, 1, 0] - e[:, 0, 0]) * (e[:, 2, 1] - e[:, 0, 1]) - (e[:, 2, 0] - e[:, 0, 0]) * (e[:, 1, 1] - e[:, 0, 1])).sum()
    a3 = .5 * np.linalg.norm(np.cross(co[:, 1] - co[:, 0], co[:, 2] - co[:, 0]), axis=1).sum()
    print(f"{ob.name}: {n} tris, atlas used {tex_area / size**2:.0%}, texel {1000 * math.sqrt(a3 / tex_area):.1f} mm")
    return im

def material(name, im, tint=None, emit=0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear()
    o = nt.nodes.new('ShaderNodeOutputMaterial'); p = nt.nodes.new('ShaderNodeBsdfPrincipled'); t = nt.nodes.new('ShaderNodeTexImage')
    t.image = im; t.interpolation = 'Closest'; p.inputs['Roughness'].default_value = .95; p.inputs['Specular IOR Level'].default_value = .1
    col = t.outputs['Color']
    if tint:   # preview of the in-game colour: alpha 1 means "multiply by the player's colour"
        x = nt.nodes.new('ShaderNodeMix'); x.data_type = 'RGBA'; x.blend_type = 'MULTIPLY'; x.inputs[7].default_value = (*tint, 1)
        nt.links.new(t.outputs['Alpha'], x.inputs[0]); nt.links.new(col, x.inputs[6]); col = x.outputs[2]
    nt.links.new(col, p.inputs['Base Color'])
    if emit: nt.links.new(col, p.inputs['Emission Color']); p.inputs['Emission Strength'].default_value = emit
    nt.links.new(p.outputs[0], o.inputs[0]); return m

def split(ob, names, mat, pivots):
    """one object per part, each with its own origin"""
    res = {}
    for i, k in enumerate(names):
        bm = bmesh.new(); bm.from_mesh(ob.data); lay = bm.faces.layers.int["part"]
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[lay] != i], context='FACES')
        me = bpy.data.meshes.new(k); me["ape"] = 1; bm.to_mesh(me); me.materials.append(mat)
        for a in ("part", "hard"): me.attributes.remove(me.attributes[a])
        o = bpy.data.objects.new(k, me); bpy.context.scene.collection.objects.link(o); o.location = b(pivots.get(k, (0, 0, 0))); res[k] = o
    bpy.data.objects.remove(ob, do_unlink=True); return res

def lights():
    for n, loc, e, s in (("Key", (1.5, 2.5, 2.2), 60, 1), ("Fill", (-2, 1.5, .8), 18, 2), ("Rim", (0, -2.5, 2), 40, 1)):
        l = bpy.data.lights.new(n, 'AREA'); l.energy = e; l.size = s; o = bpy.data.objects.new(n, l); bpy.context.scene.collection.objects.link(o)
        o.location = loc; o.rotation_euler = (Vector((0, 0, .1)) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()

def shot(path, eye, at, lens=50, res=(700, 700), bg=.05):
    sc = bpy.context.scene; cam = sc.camera
    if not cam:
        cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam); sc.camera = cam
    if not sc.world:
        sc.world = bpy.data.worlds.get("ApeWorld") or bpy.data.worlds.new("ApeWorld")
    sc.world.use_nodes = True; bgn = sc.world.node_tree.nodes.get("Background")
    if bgn: bgn.inputs[0].default_value = (bg, bg, bg * 1.1, 1)
    cam.data.lens = lens; cam.location = b(eye); cam.rotation_euler = (b(at) - b(eye)).to_track_quat('-Z', 'Y').to_euler()
    sc.render.engine = 'BLENDER_EEVEE'; sc.render.resolution_x, sc.render.resolution_y = res; sc.render.filepath = path; sc.view_settings.view_transform = 'Standard'
    with bpy.context.temp_override(window=bpy.context.window_manager.windows[0], scene=sc): bpy.ops.render.render(write_still=True, scene=sc.name)

# ---------------------------------------------------------------- skeletons and animation
def make_rig(name, bones, no_deform, iks):
    """bones: {name: (head, tail, parent)}. iks: (end of a two-bone chain, its target, the bone that copies the target's rotation)"""
    ad = bpy.data.armatures.new(name); ad["ape"] = 1; arm = bpy.data.objects.new(name, ad); bpy.context.scene.collection.objects.link(arm); vl = bpy.context.view_layer; vl.update()
    for o in [o for o in vl.objects if o]: o.select_set(False)
    arm.select_set(True); vl.objects.active = arm
    with ops_ctx(arm):
        bpy.ops.object.mode_set(mode='EDIT')
        for k, (h, t, par) in bones.items():
            e = ad.edit_bones.new(k); e.head = b(h); e.tail = b(t); e.use_deform = no_deform not in k
            if par: e.parent = ad.edit_bones[par]
        bpy.ops.object.mode_set(mode='POSE')
        for k in (".L", ".R"):
            for a, t, h in iks:
                q = arm.pose.bones[a + k].constraints.new('IK'); q.target = arm; q.subtarget = t + k; q.chain_count = 2
                q = arm.pose.bones[h + k].constraints.new('COPY_ROTATION'); q.target = arm; q.subtarget = t + k
        bpy.ops.object.mode_set(mode='OBJECT')
    return arm

def skin(ob, names, bones, radii, rigid, soft):
    """weights from the distance to each bone. rigid: {part: bone} for parts that follow one bone"""
    co = np.empty(len(ob.data.vertices) * 3); ob.data.vertices.foreach_get("co", co); co = co.reshape(-1, 3); vp = np.zeros(len(co), int)
    for poly, pt in zip(ob.data.polygons, ob.data.attributes["part"].data):
        for v in poly.vertices: vp[v] = pt.value
    keys = list(radii); D = []
    for k in keys:
        h, t = np.array(b(bones[k][0])), np.array(b(bones[k][1])); d = t - h; u = ((co - h) @ d / (d @ d)).clip(0, 1); q = np.linalg.norm(co - h - u[:, None] * d, axis=1) - radii[k]
        if k.endswith((".L", ".R")): q = q + np.where((co[:, 0] > 0) == k.endswith(".L"), 0, .5)
        D.append(q)
    D = np.array(D); wt = np.exp(-(D - D.min(0)) / soft); wt[wt < .04] = 0
    for v in range(wt.shape[1]): wt[np.argsort(wt[:, v])[:-4], v] = 0
    wt /= wt.sum(0); G = {k: ob.vertex_groups.new(name=k) for k in keys + sorted(set(rigid.values()) - set(keys))}
    for v in range(len(co)):
        r = rigid.get(names[vp[v]])
        if r: G[r].add([v], 1.0, 'REPLACE')
        else:
            for i in np.nonzero(wt[:, v])[0]: G[keys[i]].add([v], float(wt[i, v]), 'REPLACE')

def bake_action(rig, name, T, fn, step=2, loop=True):
    """fn(t) -> (rotations in degrees around Godot axes, locations in metres). t runs 0..1 for loops, else seconds"""
    rest = {k.name: k.bone.matrix_local.to_3x3() for k in rig.pose.bones}
    old = bpy.data.actions.get(name)
    if old: bpy.data.actions.remove(old)
    act = bpy.data.actions.new(name); act["ape"] = 1; act.use_fake_user = True; rig.animation_data_create(); rig.animation_data.action = act; n = round(T * 30); prev = {}
    for f in sorted(set(list(range(0, n, step)) + [n])):
        rot, loc = fn((f / n) if loop else f / 30)
        for pb in rig.pose.bones:
            k = pb.name; M = rest[k]; pb.rotation_mode = 'QUATERNION'; q = (M.inverted() @ _rot([math.radians(a) for a in rot.get(k, (0, 0, 0))]).to_3x3() @ M).to_quaternion()
            if k in prev and prev[k].dot(q) < 0: q.negate()
            prev[k] = q; pb.rotation_quaternion = q; pb.keyframe_insert("rotation_quaternion", frame=f, group=k)
            if k == "hips" or "_ik" in k: pb.location = M.inverted() @ b(loc.get(k, (0, 0, 0))); pb.keyframe_insert("location", frame=f, group=k)
    act.use_frame_range = True; act.frame_start = 0; act.frame_end = n; act.use_cyclic = loop

def export_rigged(scene, prefix, actions, path):
    """actions: {name in the .glb: action in Blender}"""
    sc = bpy.data.scenes[scene]
    for q in bpy.context.window_manager.windows: q.scene = sc
    bpy.context.view_layer.update(); obs = [o for o in sc.objects if o.name.startswith(prefix)]; rig = next(o for o in obs if o.type == 'ARMATURE'); ad = rig.animation_data
    for t in list(ad.nla_tracks): ad.nla_tracks.remove(t)
    cur = ad.action
    for n, a in actions.items(): t = ad.nla_tracks.new(); t.name = n; t.strips.new(n, 0, bpy.data.actions[a]); t.mute = True
    ad.action = None
    for o in sc.objects: o.select_set(o in obs)
    with bpy.context.temp_override(window=bpy.context.window_manager.windows[0], scene=sc, active_object=rig, selected_objects=obs):
        bpy.ops.export_scene.gltf(filepath=path, use_selection=True, use_active_scene=True, export_materials='PLACEHOLDER', export_yup=True, export_def_bones=True, export_animations=True,
            export_animation_mode='NLA_TRACKS', export_force_sampling=True, export_optimize_animation_size=True, export_skins=True)
    ad.action = cur; print("exported", path)
