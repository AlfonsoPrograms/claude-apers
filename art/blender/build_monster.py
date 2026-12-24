"""The Chase monster: a starved, stretched version of the players' own species.
Faces +z in Godot axes. Writes models/monster/monster.png; export_monster.py writes the .glb."""
import sys, importlib, random
ROOT = globals().get("ROOT", "C:/GodotProjects/vr-test")
sys.path.insert(0, ROOT + "/art/blender"); import apelib; importlib.reload(apelib); from apelib import *
sc = new_scene("Monster"); sc.render.fps = 30; P = {}; R = random.Random(4)

c = Clay()                                                                    # ---- body
c.ell((0, 1.33, -.02), (.35, .43, .27)); c.ell((0, 1.475, 0), (.42, .10, .17)); c.ell((0, .90, -.07), (.25, .17, .17))
c.chain([(0, .93, -.08), (0, 1.06, -.07), (0, 1.20, -.05)], [.075, .062, .085]); c.chain([(0, 1.46, 0), (0, 1.53, .08), (0, 1.57, .19)], [.085, .066, .070])
for i in range(6):                                                            # ribs
    y = 1.165 + i * .052; k = math.sqrt(max(0, 1 - ((y - 1.33) / .225) ** 2)); a, d = .183 * k + .004, .143 * k + .004
    for s in (-1, 1):
        pts = [(s * a * math.sin(t), y - .035 * math.cos(t), -.02 + d * math.cos(t)) for t in (.28, .7, 1.15, 1.6, 2.1, 2.7)]
        c.chain(pts, [.0135] * 6, seg=8)
for i in range(13):                                                           # vertebrae pushing through the back
    t = i / 12; y = .90 + t * .60; z = -.150 - .045 * math.sin(max(0, (t - .3) / .7) * math.pi); c.limb((0, y, z + .03), (0, y + .012, z - .022), .021, .009)
for s in (-1, 1):
    S, E, W = (s * .23, 1.47, .02), (s * .33, 1.0, -.05), (s * .31, .50, .07)
    c.ell(S, (.14, .15, .14)); c.chain([S, (s * .285, 1.24, -.01), E], [.058, .046, .037]); c.ell(E, (.088, .09, .095))
    c.chain([E, (s * .332, .84, -.01), W], [.040, .046, .029]); c.ell((s * .31, .42, .092), (.062, .17, .105)); c.ell((s * .31, .355, .108), (.066, .07, .125))
    for z, L in ((.150, 1.0), (.082, .94)):                                   # two long fingers and a thumb, like the players
        a = (s * .31, .35, z - .012); m = (s * .322, .35 - .085 * L, z + .012); e = (s * .312, .35 - .165 * L, z - .002)
        c.chain([a, m, e], [.021, .0185, .015]); c.ell(m, (.043, .043, .043)); c.limb(e, (s * .300, e[1] - .085, e[2] - .012), .0135, .001, hard=True, seg=5)
    a, m, e = (s * .285, .41, .125), (s * .245, .345, .165), (s * .235, .285, .170); c.chain([a, m, e], [.020, .0175, .014]); c.limb(e, (s * .237, .215, .160), .0125, .001, hard=True, seg=5)
    H, K, A = (s * .10, .86, -.06), (s * .15, .47, .08), (s * .14, .10, -.10)
    c.chain([H, (s * .13, .68, .02), K], [.075, .062, .043]); c.ell(K, (.10, .105, .105)); c.chain([K, (s * .148, .33, 0), A], [.042, .046, .027])
    c.ell((s * .145, .045, -.02), (.085, .062, .22))
    for x in (-.03, 0, .03): c.limb((s * .15 + x, .035, .05), (s * .15 + x * 1.5, .022, .125), .020, .015); c.limb((s * .15 + x * 1.5, .024, .125), (s * .15 + x * 1.7, .004, .175), .012, .001, hard=True, seg=5)
    for i in range(15):                                                       # matted fur hanging off the shoulders and back
        t = i / 14; x = .07 + .19 * R.random(); y = 1.50 - .20 * t + .02 * R.random(); z = -.10 - .05 * R.random() + (.06 if x > .2 else 0)
        c.limb((s * x * .9, y, z), (s * (x + .035), y - .13 - .07 * R.random(), z - .045), .036, .003, caps=False, seg=7)
    for i in range(7): t = i / 6; c.limb((s * .335, .98 - .36 * t, -.035 + .06 * t), (s * .372, .89 - .36 * t, -.085 + .05 * t), .027, .003, caps=False, seg=6)
P["Body"] = c.mesh(.0095, 4300, smooth=1)

c = Clay()                                                                    # ---- skull-like head
c.ell((0, 1.665, .215), (.245, .26, .30)); c.ell((0, 1.755, .175), (.085, .11, .27), (.12, 0, 0)); c.ell((0, 1.72, .12), (.17, .15, .18)); c.ell((0, 1.575, .355), (.150, .10, .17)); c.ell((0, 1.62, .33), (.17, .14, .14))
c.ell((0, 1.548, .30), (.155, .07, .20))
for s in (-1, 1): c.ell((s * .058, 1.700, .342), (.125, .042, .075), (.1, 0, s * .22)); c.ell((s * .092, 1.598, .315), (.055, .045, .15), (0, s * -.25, s * .15)); c.ell((s * .128, 1.655, .20), (.025, .07, .05))
cut = [((s * .060, 1.648, .398), (.088, .074, .13)) for s in (-1, 1)] + [((s * .016, 1.607, .452), (.022, .044, .06)) for s in (-1, 1)] + [((s * .150, 1.625, .285), (.05, .07, .11)) for s in (-1, 1)]
def teeth(c, y, L, up, zc, rx, rz, n):
    for i in range(n):
        t = (i / (n - 1) - .5) * 2.5; can = 1.7 if i in (1, n - 2) else 1.0; w = .021 if can == 1 else .023; q = L * can * (.88 + .24 * R.random())
        c.box((rx * math.sin(t), y + (q / 2 if up else -q / 2), zc + rz * math.cos(t)), (w, q, .015), (math.pi * 0 if not up else 0, t, (R.random() - .5) * .16), taper=.45 if not up else 1)
        if up:
            bmv = c.hard.verts; bmv.ensure_lookup_table()
            for v in bmv[-8:]:
                if v.co.z > y + q / 2: v.co.x += (rx * math.sin(t) - v.co.x) * .5
teeth(c, 1.538, .036, False, .315, .066, .112, 10)
P["Head"] = c.mesh(.0065, 1150, smooth=1, carve=cut)
c = Clay()                                                                    # ---- jaw
for s in (-1, 1): c.chain([(s * .088, 1.555, .205), (s * .085, 1.480, .255), (s * .060, 1.462, .375), (0, 1.458, .425)], [.024, .027, .025, .027])
c.ell((0, 1.466, .32), (.12, .03, .19)); c.ell((0, 1.448, .418), (.075, .045, .05)); teeth(c, 1.478, .030, True, .315, .060, .098, 9)
P["Jaw"] = c.mesh(.0065, 420, smooth=1)
c = Clay()
for s in (-1, 1): c.ell((s * .060, 1.646, .352), (.019, .019, .018), hard=True, seg=8)
c.soft.free(); eb = c.hard; bmesh.ops.triangulate(eb, faces=eb.faces[:]); eb.faces.layers.int.new("hard")
for f in eb.faces: f.smooth = True

ob, names = join_parts(P, "MonsterBody"); unwrap(ob, 66, .0015)
def tone(rgb, r, amt=.16):
    k = np.select([r < .2, r < .75], [1 - amt, 1.0], 1 + amt * .7)[:, None]; return np.clip(np.array(rgb) * k, 0, 1)
def blot(p, f, s):   # soft blotches, so the skin looks stained rather than evenly noisy
    return (np.sin(p[:, 0] * f + s) * np.sin(p[:, 1] * f * .8 + 2 * s) * np.sin(p[:, 2] * f * 1.1 + 3 * s) + 1) / 2
def colour(part, p, n, hard, r):
    x, y, z = p.T; ax = np.abs(x); o = np.ones((len(p), 4)); j = (r - .5)
    SKIN, GREY, FUR, BLACK, BONE = (.58, .54, .47), (.33, .29, .27), (.050, .043, .046), (.012, .009, .010), (.72, .66, .48)
    def put(m, rgb, amt=.16): o[m, :3] = tone(rgb, r[m], amt)
    put(np.ones(len(p), bool), SKIN); put(blot(p, 26, 1.3) + j * .5 > .72, (.44, .38, .34)); put(blot(p, 41, .4) + j * .4 > .86, (.33, .25, .22))
    if part == "Body":
        if hard: put(np.ones(len(p), bool), BLACK); return o
        tors = (ax < .20) & (y > 1.0) & (y < 1.47); k = np.sqrt(np.clip(1 - ((y - 1.33) / .225) ** 2, .02, 1)); el = np.hypot(x / (.183 * k), (z + .02) / (.143 * k))
        put(tors & (z > -.08) & (el < 1.025) & (y > 1.12), (.17, .12, .12)); put(tors & (y < 1.14) & (z > -.10), (.38, .33, .30))
        fur = ((z + j * .05 < -.085) & (y > .82) & (ax < .28)) | ((y + j * .07 > 1.475) & (z < .06)) | ((ax > .19) & (y + j * .1 > 1.30))
        fur |= (ax > .22) & (y < 1.02) & (y > .52) & ((ax + j * .04 > .352) | (z + j * .05 < -.055 + (.98 - y) * .16)); fur |= (y < .92) & (y + j * .1 > .60) & (ax < .22) & (z + j * .06 < .045)
        put(fur, FUR, .45); d = np.clip((.47 - y) / .22, 0, 1); arm = ax > .215
        put(arm & (y < .52) & (r < d * 1.3), (.10, .075, .075)); put(~arm & (y < .13) & (r < .75), (.13, .10, .095))
        nk = (y > 1.45) & (z > .03) & (ax < .1); put(nk & (np.sin(ax * 210) > .3), GREY)
    else:
        dark = (.030, .016, .018)
        if hard: put(np.ones(len(p), bool), BONE, .12); root = (y > 1.522) if part == "Head" else (y < 1.490); put(root & (r < .8), (.34, .20, .12)); return o
        if part == "Head":
            put((z + j * .05 < .17) | ((y + j * .05 > 1.765) & (z < .30)), FUR, .45)
            s = np.hypot((ax - .060) / .056, (y - 1.648) / .050); f = z > .30; put(f & (s + j * .3 < 1.12), GREY); put(f & (s + j * .12 < .92), BLACK)
            put(f & (z > .38) & (np.hypot((ax - .016) / .016, (y - 1.607) / .027) < 1), BLACK); put((ax > .115) & (np.hypot((y - 1.625) / .045, (z - .285) / .06) < 1), GREY)
            put(f & (ax < .05) & (np.abs(np.sin(y * 330)) < .33) & (y > 1.56) & (y < 1.60), GREY)
            tear = f & (np.abs(ax - .062 - .02 * (1.61 - y)) < .010) & (y < 1.615) & (y > 1.555); put(tear, (.10, .06, .06)); put((y + j * .012 < 1.545) & (z > .24), (.25, .055, .05)); put((n[:, 1] < -.6) & (z > .17), dark)
        else: put((y + j * .012 > 1.476) & (z > .27) & (ax < .078), (.22, .055, .05)); put((n[:, 1] > .45) & (z > .23) & (ax < .062) & (z < .40), dark)
    return o
im = paint(ob, names, 256, colour, ROOT + "/models/monster/monster.png", seed=11); mat = material("MonsterSkin", im); ob.data.materials.append(mat)
em = bpy.data.meshes.new("MonsterEyes"); em["ape"] = 1; eb.to_mesh(em); eyes = bpy.data.objects.new("MonsterEyes", em); sc.collection.objects.link(eyes)
m = bpy.data.materials.get("MonsterEye") or bpy.data.materials.new("MonsterEye"); m.use_nodes = True; pb = next(q for q in m.node_tree.nodes if q.type == 'BSDF_PRINCIPLED'); pb.inputs['Emission Color'].default_value = (1, .75, .35, 1); pb.inputs['Emission Strength'].default_value = 6; em.materials.append(m)

# ---- skeleton
B = {"hips": ((0, .86, -.08), (0, 1.02, -.06), None), "spine": ((0, 1.02, -.06), (0, 1.24, -.04), "hips"), "chest": ((0, 1.24, -.04), (0, 1.50, .04), "spine"),
     "neck": ((0, 1.50, .04), (0, 1.57, .17), "chest"), "head": ((0, 1.57, .17), (0, 1.62, .42), "neck"), "jaw": ((0, 1.545, .205), (0, 1.46, .40), "head")}
RAD = {"hips": .09, "spine": .08, "chest": .17, "neck": .07}
for s, k in ((1, ".L"), (-1, ".R")):
    B.update({"upperarm" + k: ((s * .23, 1.47, .02), (s * .33, 1.0, -.05), "chest"), "forearm" + k: ((s * .33, 1.0, -.05), (s * .31, .50, .07), "upperarm" + k), "hand" + k: ((s * .31, .50, .07), (s * .31, .35, .11), "forearm" + k),
              "fingers" + k: ((s * .31, .35, .11), (s * .31, .13, .115), "hand" + k), "thigh" + k: ((s * .10, .86, -.06), (s * .15, .47, .08), "hips"), "shin" + k: ((s * .15, .47, .08), (s * .14, .10, -.10), "thigh" + k), "foot" + k: ((s * .14, .10, -.10), (s * .15, .02, .10), "shin" + k),
              "hand_ik" + k: ((s * .31, .50, .07), (s * .31, .35, .11), None), "foot_ik" + k: ((s * .14, .10, -.10), (s * .15, .02, .10), None)})
    RAD.update({"upperarm" + k: .05, "forearm" + k: .042, "hand" + k: .04, "fingers" + k: .025, "thigh" + k: .06, "shin" + k: .042, "foot" + k: .035})
ad = bpy.data.armatures.new("MonsterRig"); ad["ape"] = 1; arm = bpy.data.objects.new("MonsterRig", ad); sc.collection.objects.link(arm); vl = bpy.context.view_layer; vl.update()
for o in [o for o in vl.objects if o]: o.select_set(False)
arm.select_set(True); vl.objects.active = arm
with ops_ctx(arm):
    bpy.ops.object.mode_set(mode='EDIT')
    for k, (h, t, par) in B.items():
        e = ad.edit_bones.new(k); e.head = b(h); e.tail = b(t); e.use_deform = "_ik" not in k
        if par: e.parent = ad.edit_bones[par]
    bpy.ops.object.mode_set(mode='POSE')
    for k in (".L", ".R"):
        for a, t, h in (("forearm", "hand_ik", "hand"), ("shin", "foot_ik", "foot")):
            q = arm.pose.bones[a + k].constraints.new('IK'); q.target = arm; q.subtarget = t + k; q.chain_count = 2
            q = arm.pose.bones[h + k].constraints.new('COPY_ROTATION'); q.target = arm; q.subtarget = t + k
    bpy.ops.object.mode_set(mode='OBJECT')
# ---- weights from distance to each bone
co = np.empty(len(ob.data.vertices) * 3); ob.data.vertices.foreach_get("co", co); co = co.reshape(-1, 3); vp = np.zeros(len(co), int)
for poly, pt in zip(ob.data.polygons, ob.data.attributes["part"].data):
    for v in poly.vertices: vp[v] = pt.value
keys = list(RAD); D = []
for k in keys:
    h, t = np.array(b(B[k][0])), np.array(b(B[k][1])); d = t - h; u = ((co - h) @ d / (d @ d)).clip(0, 1); q = np.linalg.norm(co - h - u[:, None] * d, axis=1) - RAD[k]
    if k.endswith((".L", ".R")): q = q + np.where((co[:, 0] > 0) == k.endswith(".L"), 0, .5)
    D.append(q)
D = np.array(D); wt = np.exp(-(D - D.min(0)) / .022); wt[wt < .04] = 0
for v in range(wt.shape[1]):
    i = np.argsort(wt[:, v])[:-4]; wt[i, v] = 0
wt /= wt.sum(0); G = {k: ob.vertex_groups.new(name=k) for k in keys + ["head", "jaw"]}
for v in range(len(co)):
    if vp[v] == 0:
        for i in np.nonzero(wt[:, v])[0]: G[keys[i]].add([v], float(wt[i, v]), 'REPLACE')
    else: G[["", "head", "jaw"][vp[v]]].add([v], 1.0, 'REPLACE')
eyes.vertex_groups.new(name="head").add(list(range(len(em.vertices))), 1.0, 'REPLACE')
for o in (ob, eyes): o.parent = arm; o.modifiers.new("Armature", 'ARMATURE').object = arm
for a in ("part", "hard"): ob.data.attributes.remove(ob.data.attributes[a])
lights()
exec(compile(open(ROOT + "/art/blender/monster_anims.py").read(), "monster_anims.py", "exec"), globals())
