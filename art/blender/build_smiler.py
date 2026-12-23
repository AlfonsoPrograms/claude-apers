"""The Dreamcore monster: a pale, far too tall party guest with a smile that never moves.
Built at half size (1.75 m) and shown at double size in Godot. Faces +z in Godot axes.
Writes models/smiler/smiler.png; export_smiler.py writes the .glb."""
import sys, importlib, random
ROOT = globals().get("ROOT", "C:/GodotProjects/vr-test")
sys.path.insert(0, ROOT + "/art/blender"); import apelib; importlib.reload(apelib); from apelib import *
sc = new_scene("Smiler"); sc.render.fps = 30; P = {}; R = random.Random(9)

c = Clay()                                                                    # ---- body: smooth and starved, like a melted mannequin
c.ell((0, 1.24, 0), (.235, .36, .155)); c.ell((0, 1.375, 0), (.33, .075, .11)); c.ell((0, .86, -.01), (.20, .15, .135)); c.ell((0, 1.05, .012), (.155, .22, .12))
c.chain([(0, 1.38, 0), (0, 1.47, .01), (0, 1.56, .015)], [.050, .036, .038])
for i in range(4):
    for s in (-1, 1): c.chain([(s * .03, 1.16 + i * .045, .078), (s * .085, 1.175 + i * .045, .062), (s * .118, 1.20 + i * .045, .01)], [.009] * 3, seg=6)
for i in range(10): t = i / 9; c.limb((0, .90 + t * .46, -.05), (0, .905 + t * .46, -.083), .016, .006)
for s in (-1, 1):
    S, E, W = (s * .165, 1.375, 0), (s * .205, .86, -.035), (s * .195, .36, .045)
    c.ell(S, (.085, .09, .085)); c.chain([S, (s * .19, 1.12, -.01), E], [.037, .029, .026]); c.ell(E, (.060, .066, .064)); c.chain([E, (s * .205, .62, -.005), W], [.026, .027, .019])
    c.ell((s * .194, .30, .055), (.040, .10, .075))
    for z, L in ((.085, 1.0), (.055, 1.08), (.025, .95)):                      # three long fingers and a thumb
        a, m, e = (s * .194, .265, z - .004), (s * .203, .265 - .085 * L, z + .006), (s * .196, .265 - .175 * L, z - .004)
        c.chain([a, m, e], [.0125, .0112, .0075]); c.ell(m, (.027,) * 3)
    c.chain([(s * .182, .325, .085), (s * .160, .265, .118), (s * .156, .195, .122)], [.012, .0105, .007])
    H, K, A = (s * .068, .84, -.005), (s * .082, .44, .028), (s * .078, .06, -.035)
    c.chain([H, (s * .08, .64, .015), K], [.058, .046, .033]); c.ell(K, (.072, .078, .076)); c.chain([K, (s * .082, .25, -.005), A], [.032, .032, .019]); c.ell((s * .080, .028, .03), (.060, .044, .185))
P["Body"] = c.mesh(.0085, 3300, smooth=2)

HC, HR = (0, 1.665, .03), (.118, .140, .122)                                  # ---- a head that is too big, too round and too clean
c = Clay(); c.ell(HC, tuple(2 * r for r in HR), seg=24); c.ell((0, 1.575, .035), (.13, .08, .13))
for s in (-1, 1): c.ell((s * .045, 1.690, .130), (.05, .045, .03))
P["Head"] = c.mesh(.0075, 800, smooth=1, carve=[((s * .046, 1.692, .152), (.040, .046, .046)) for s in (-1, 1)])
def face(t, y, out=1.0):                                                       # a point on the face: t = angle to the side
    k = math.sqrt(max(0, 1 - ((y - HC[1]) / HR[1]) ** 2)); return (HR[0] * k * math.sin(t) * out, y, HC[2] + HR[2] * k * math.cos(t) * out)
def smile(t): return 1.590 + .062 * (abs(t) / 1.15) ** 2.1                     # corners almost reach the eyes
c = Clay(); N = 15
c.ell((0, 1.5, 0), (.01, .01, .01))
def tooth(t, y, h, w): p = face(t, y, 1.012); c.box(p, (w, h, .010), (-.22, t, 0))
for i in range(N):
    t = (i / (N - 1) - .5) * 2.16; taper = 1 - .45 * (abs(t) / 1.08) ** 2; y = smile(t); h = .0225 * taper
    tooth(t, y + h * .54, h, .0129); tooth(t, y - h * .54, h * .92, .0124)
c.soft.free(); gb = c.hard; n_teeth = len(gb.faces); e = Clay()
for s in (-1, 1): e.ell((s * .046, 1.692, .128), (.0125,) * 3, hard=True, seg=8)
tm = bpy.data.meshes.new("t"); e.hard.to_mesh(tm); gb.from_mesh(tm); bpy.data.meshes.remove(tm); bmesh.ops.triangulate(gb, faces=gb.faces[:])
hat = Clay(); hat.limb((.018, 1.785, .005), (.062, 2.00, -.012), .060, .002, hard=True, seg=10); hat.ell((.064, 2.008, -.013), (.036,) * 3, hard=True, seg=6); hat.soft.free()   # ---- party hat
hb = hat.hard; bmesh.ops.triangulate(hb, faces=hb.faces[:]); hb.faces.layers.int.new("hard"); P["Hat"] = hb

ob, names = join_parts(P, "SmilerBody"); unwrap(ob, 66, .002)
def tone(rgb, r, amt=.07): k = np.select([r < .2, r < .75], [1 - amt, 1.0], 1 + amt * .6)[:, None]; return np.clip(np.array(rgb) * k, 0, 1)
def blot(p, f, s): return (np.sin(p[:, 0] * f + s) * np.sin(p[:, 1] * f * .8 + 2 * s) * np.sin(p[:, 2] * f * 1.1 + 3 * s) + 1) / 2
def colour(part, p, n, hard, r):
    x, y, z = p.T; ax = np.abs(x); o = np.ones((len(p), 4)); al = np.ones(len(p), bool); j = r - .5
    def put(m, rgb, amt=.07): o[m, :3] = tone(rgb, r[m], amt)
    SKIN, SHADE, PINK, DARK = (.93, .90, .87), (.80, .76, .76), (.90, .66, .66), (.05, .035, .045)
    if part == "Hat":
        t = (y - 1.785) / .215; ball = y > 1.992; stripe = np.sin(t * 17 + np.arctan2(z, x - .03)) > 0; put(al, (.96, .93, .86)); put(stripe, (.93, .35, .50)); put(ball, (.98, .85, .30)); return o
    put(al, SKIN); put(blot(p, 23, .7) + j * .4 > .82, SHADE)
    if part == "Body":
        for jy, w in ((.86, .035), (.44, .035), (1.38, .03)): put((np.abs(y - jy) + np.abs(j) * .05 < w) & (ax > .05) & ((ax > .16) | (y < .5)), PINK)
        d = np.clip((.30 - y) / .20, 0, 1); put((ax > .14) & (y < .30) & (r < d * .9), PINK); put((ax > .14) & (y < .12), (.62, .33, .36)); put((y < .03) & (ax < .13), SHADE)
        put((ax < .13) & (y > 1.13) & (y < 1.33) & (np.abs(((y - 1.137) / .045) % 1 - .5) < .17) & (np.abs(z) < .09), SHADE)
    else:
        e = np.hypot((ax - .046) / .027, (y - 1.692) / .030); f = z > .06; put(f & (e + j * .25 < 1.25), SHADE); put(f & (e + j * .1 < .92), (.008, .006, .010), .0)
        t = np.arctan2(ax / HR[0], (z - HC[2]) / HR[2]); m = np.abs(y - (1.590 + .062 * (t / 1.15) ** 2.1)); w = .031 * np.sqrt(np.clip(1 - (t / 1.17) ** 6, 0, 1))
        put((t < 1.2) & (m < w + .006 + j * .006), (.72, .22, .27)); put((t < 1.17) & (m < w), DARK)
        ck = np.hypot((t - .93) / .28, (y - 1.655) / .030); put((ck + j * .5 < .9) & (m > w + .004) & f, (.96, .58, .62))   # rosy cheeks
    return o
im = paint(ob, names, 256, colour, ROOT + "/models/smiler/smiler.png", seed=5); mat = material("SmilerSkin", im); ob.data.materials.append(mat)
gm = bpy.data.meshes.new("SmilerGlow"); gm["ape"] = 1; gb.to_mesh(gm); glow = bpy.data.objects.new("SmilerGlow", gm); sc.collection.objects.link(glow)
m = bpy.data.materials.get("SmilerGlow") or bpy.data.materials.new("SmilerGlow"); m.use_nodes = True; pb = next(q for q in m.node_tree.nodes if q.type == 'BSDF_PRINCIPLED'); pb.inputs['Base Color'].default_value = (.95, .93, .85, 1); pb.inputs['Emission Color'].default_value = (1, .97, .88, 1); pb.inputs['Emission Strength'].default_value = .5; gm.materials.append(m)

# ---- skeleton
B = {"hips": ((0, .84, 0), (0, 1.0, .01), None), "spine": ((0, 1.0, .01), (0, 1.18, 0), "hips"), "chest": ((0, 1.18, 0), (0, 1.40, 0), "spine"), "neck": ((0, 1.40, 0), (0, 1.55, .015), "chest"), "head": ((0, 1.55, .015), (0, 1.60, .22), "neck")}
RAD = {"hips": .08, "spine": .07, "chest": .11, "neck": .036}
for s, k in ((1, ".L"), (-1, ".R")):
    B.update({"upperarm" + k: ((s * .165, 1.375, 0), (s * .205, .86, -.035), "chest"), "forearm" + k: ((s * .205, .86, -.035), (s * .195, .36, .045), "upperarm" + k), "hand" + k: ((s * .195, .36, .045), (s * .194, .265, .055), "forearm" + k),
              "fingers" + k: ((s * .194, .265, .055), (s * .196, .09, .052), "hand" + k), "thigh" + k: ((s * .068, .84, -.005), (s * .082, .44, .028), "hips"), "shin" + k: ((s * .082, .44, .028), (s * .078, .06, -.035), "thigh" + k), "foot" + k: ((s * .078, .06, -.035), (s * .08, .02, .11), "shin" + k),
              "hand_ik" + k: ((s * .195, .36, .045), (s * .194, .265, .055), None), "foot_ik" + k: ((s * .078, .06, -.035), (s * .08, .02, .11), None)})
    RAD.update({"upperarm" + k: .033, "forearm" + k: .027, "hand" + k: .03, "fingers" + k: .018, "thigh" + k: .047, "shin" + k: .032, "foot" + k: .028})
arm = make_rig("SmilerRig", B, "_ik", (("forearm", "hand_ik", "hand"), ("shin", "foot_ik", "foot")))
skin(ob, names, B, RAD, {"Head": "head", "Hat": "head"}, .018)
glow.vertex_groups.new(name="head").add(list(range(len(gm.vertices))), 1.0, 'REPLACE')
for o in (ob, glow): o.parent = arm; o.modifiers.new("Armature", 'ARMATURE').object = arm
for a in ("part", "hard"): ob.data.attributes.remove(ob.data.attributes[a])
lights()
exec(compile(open(ROOT + "/art/blender/smiler_anims.py").read(), "smiler_anims.py", "exec"), globals())
