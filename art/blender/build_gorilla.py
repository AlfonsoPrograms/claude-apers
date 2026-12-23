"""Party Apers gorilla. Run inside Blender (Scripting tab). Writes models/gorilla/gorilla.glb + gorilla.png."""
import sys, os, importlib
ROOT = globals().get("ROOT", "C:/GodotProjects/vr-test")
sys.path.insert(0, ROOT + "/art/blender"); import apelib; importlib.reload(apelib); from apelib import *

sc = new_scene("Gorilla"); P = {}

# --- head: origin is the player's camera
c = Clay()
c.ell((0, .025, .025), (.25, .235, .27)); c.ell((0, .125, .055), (.10, .10, .20), (-.25, 0, 0)); c.ell((0, .055, .125), (.17, .19, .12))
c.ell((0, .072, -.098), (.215, .05, .09))
for s in (-1, 1):
    c.ell((s * .062, .068, -.108), (.10, .048, .075), (0, 0, s * -.16)); c.ell((s * .075, -.035, -.05), (.12, .13, .15)); c.ell((s * .138, .012, .02), (.035, .085, .07), (0, s * .4, 0))
c.ell((0, -.035, -.115), (.165, .085, .125)); c.ell((0, -.012, -.15), (.085, .045, .06)); c.ell((0, -.01, -.09), (.17, .12, .09))
P["Head"] = c.mesh(.0065, 760)
# --- jaw: origin is the hinge
c = Clay(); c.ell((0, -.034, -.078), (.145, .052, .125)); c.ell((0, -.045, -.115), (.09, .045, .06)); c.ell((0, -.03, -.02), (.15, .05, .08))
for s in (-1, 1): c.box((s * .034, -.004, -.124), (.016, .022, .013), taper=1.0)
P["Jaw"] = c.mesh(.0065, 170)
# --- eyes
c = Clay()
for s in (-1, 1): c.ell((s * .05, 0, 0), (.066, .066, .05), hard=True, seg=10)
c.soft.free(); bm = c.hard; bmesh.ops.triangulate(bm, faces=bm.faces[:]); lay = bm.faces.layers.int.new("hard")
for f in bm.faces: f.smooth = True
def block(pos, size, tag):            # square pupils and glints, to match the pixels
    n0 = len(bm.faces); r = bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(b(pos)) @ Matrix.Diagonal((size[0], size[2], size[1], 1)))
    bmesh.ops.triangulate(bm, faces=list({f for v in r['verts'] for f in v.link_faces})); bm.faces.ensure_lookup_table()
    for f in bm.faces:
        if f.index >= n0 or f.index == -1: f[lay] = tag
    bm.faces.index_update()
for s in (-1, 1): block((s * .047, 0, -.018), (.034, .036, .020), 1); block((s * .047 - .008, .009, -.0225), (.011, .011, .014), 2)
P["Eyes"] = bm
# --- torso: origin is the neck
c = Clay()
c.ell((0, .03, .02), (.17, .19, .18)); c.ell((0, -.11, .005), (.37, .29, .26)); c.ell((0, -.25, 0), (.30, .25, .25)); c.ell((0, -.03, .075), (.33, .19, .19)); c.ell((0, -.30, .05), (.25, .16, .22))
for s in (-1, 1): c.ell((s * .078, -.095, -.095), (.165, .135, .10), (0, 0, s * .15)); c.ell((s * .185, -.03, 0), (.155, .16, .16)); c.ell((s * .11, .02, .04), (.17, .11, .14), (0, 0, s * -.5))
P["Torso"] = c.mesh(.010, 620)
c = Clay()
for s in (-1, 1): c.ell((s * .068, -.005, .005), (.165, .175, .165))
c.ell((0, .03, -.03), (.2, .13, .14)); P["Butt"] = c.mesh(.009, 240)
# --- arms: +y runs from the shoulder/elbow end to the far end, centred, 0.38 m long. +x is the outside of the elbow
c = Clay(); c.chain([(0, -.19, 0), (0, -.08, 0), (0, .06, 0), (0, .19, 0)], [.058, .066, .058, .047]); c.ell((-.018, -.02, 0), (.10, .17, .105)); P["UpperArm"] = c.mesh(.008, 200)
c = Clay(); c.chain([(0, -.19, 0), (0, -.09, 0), (0, .05, 0), (0, .19, 0)], [.05, .064, .055, .040]); c.ell((.018, -.10, 0), (.10, .18, .11))
for y, x in ((-.17, .05), (-.10, .062), (-.02, .058)): c.limb((x - .02, y + .03, 0), (x + .022, y - .035, 0), .026, .004, caps=False)   # fur tufts
P["Forearm"] = c.mesh(.008, 230)
# --- hands: three digits, palm faces -y, fingers toward -z, thumb on the inside
for side, nm in ((-1, "HandL"), (1, "HandR")):
    c = Clay(); t = -side
    c.ell((0, 0, .005), (.118, .058, .12)); c.ell((0, .004, .05), (.082, .06, .07)); c.ell((-t * .02, -.004, -.02), (.09, .056, .09))
    for x, L, sp in ((-.031, .92, -.10), (.031, 1.0, .10)):
        a = (x, .006, -.045); m = (x + sp * .045, .010, -.045 - .048 * L); e = (x + sp * .075, -.010, -.045 - .088 * L)
        c.chain([a, m, e], [.028, .0255, .0235]); c.ell((a[0], .012, a[2] - .004), (.058, .05, .05))
    c.chain([(t * .040, -.004, .012), (t * .073, -.004, -.018), (t * .086, -.011, -.052)], [.028, .0255, .0225])
    P[nm] = c.mesh(.0055, 600, smooth=1, sym=False)

ob, names = join_parts(P, "GorillaAtlas"); unwrap(ob)

def fur(base, r, lo=.72):          # chunky fur: a few flat brightness steps, no blending
    k = np.select([r < .16, r < .42, r < .86], [lo, lo + .13, 1.0], 1.12); return np.clip(base * k, 0, 1)
def tone(rgb, r, amt=.14):
    k = np.select([r < .2, r < .75], [1 - amt, 1.0], 1 + amt * .7)[:, None]; return np.clip(np.array(rgb) * k, 0, 1)
def colour(part, p, n, hard, r):
    x, y, z = p.T; o = np.ones((len(p), 4)); j = (r - .5) * .012       # jitter makes pixel-ragged borders
    def fixed(m, rgb, amt=.14): o[m, :3] = tone(rgb, r[m], amt); o[m, 3] = 0
    SKIN, SKIN2, DARK = (.40, .33, .30), (.32, .26, .24), (.10, .075, .075)
    if part == "Eyes":
        o[:, :3] = [(.95, .95, .90), (.02, .02, .03), (1, 1, 1)][hard]; o[:, 3] = 0; return o
    if part == "Head":
        g = fur(.86 + .9 * np.clip(y, -.1, .12) * .8, r); o[:, :3] = g[:, None]
        face = (z + j < -.055) & (y + j < .066) & (y > -.12) & (np.abs(x) + j < .098 - .25 * np.clip(y - .02, 0, 1)); fixed(face, SKIN)
        fixed(face & (y < -.018) & (z < -.10), (.47, .39, .35))
        sock = face & (np.hypot((np.abs(x) - .05) / .040, (y - .030) / .036) < 1); fixed(sock, SKIN2)
        fixed((np.hypot((np.abs(x) - .020) / .013, (y + .012) / .009) < 1) & (z < -.14), DARK, 0)
        fixed((n[:, 1] < -.72) & (z < -.03) & (y < -.05) & (np.abs(x) < .06), (.33, .07, .08)); ear = (np.abs(x) > .143) & (n[:, 2] < .2); fixed(ear, SKIN2)
        br = (y > .062) & (z < -.085); o[br, :3] *= .72
    elif part == "Jaw":
        fixed(np.ones(len(p), bool), (.93, .90, .80) if hard else (.44, .36, .33), .05 if hard else .14)
        if not hard: fixed((n[:, 1] > .55) & (y > -.024), (.42, .09, .10)); f = (z > -.03) & (y < -.03); o[f, :3] = fur(.75, r[f])[:, None]; o[f, 3] = 1
    elif part == "Torso":
        o[:, :3] = fur(.90 + .35 * np.clip(y + .1, -.25, .1), r)[:, None]
        ch = (z < -.045) & (np.hypot((x + j) / .135, (y + .105 + j) / .095) < 1); fixed(ch, (.36, .30, .275)); fixed(ch & (np.abs(x) < .006), SKIN2)
        fixed(ch & (y < -.155) & (np.abs(x) > .02), SKIN2)
        bk = (z > .06) & (y < -.08) & (r > .25); o[bk, :3] = np.clip(o[bk, :3] * 1.22, 0, 1)        # lighter saddle on the back
    elif part == "Butt":
        o[:, :3] = fur(.84, r)[:, None]; m = (z > .055) & (np.hypot((np.abs(x) - .068 + j) / .05, (y + .005) / .05) < 1); fixed(m, (.50, .33, .32))
    elif part in ("UpperArm", "Forearm"):
        k = .92 - (.5 * y if part == "Forearm" else .25 * y); o[:, :3] = fur(k, r, .68)[:, None]
    else:
        side = 1 if part == "HandR" else -1; back = n[:, 1] > -.25
        o[:, :3] = fur(.72, r)[:, None]; tip = (z < -.058) | (x * -side > .060); fixed(tip, SKIN2)
        fixed(~back, (.27, .22, .21)); fixed(~back & (np.hypot(x / .042, (z - .01) / .036) < 1), SKIN)
        nail = back & (n[:, 1] > .1) & ((z < -.121) | ((x * -side > .076) & (z < -.062))); fixed(nail, (.13, .11, .11), .05)
    return o
im = paint(ob, names, 256, colour, ROOT + "/models/gorilla/gorilla.png")
mat = material("GorillaFur", im, tint=(.55, .25, .12))
rest = {"Head": (0, 0, 0), "Jaw": (0, -.045, -.035), "Eyes": (0, .03, -.125), "Torso": (0, -.115, .035), "Butt": (0, -.425, .12), "UpperArm": (.6, 0, 0), "Forearm": (.8, 0, 0), "HandL": (-.25, -.5, -.25), "HandR": (.25, -.5, -.25)}
parts = split(ob, names, mat, rest); lights()

# --- finger bones: trigger closes the index finger (next to the thumb), grip closes the outer one and the thumb
def rig_hand(nm, side):
    t = -side; ob = parts[nm]; F = lambda x, L, sp: [(x, .006, -.045), (x + sp * .045, .010, -.045 - .048 * L), (x + sp * .080, -.014, -.045 - .110 * L)]
    left, right = F(-.031, .92, -.10), F(.031, 1.0, .10); idx, out = (right, left) if t > 0 else (left, right)
    th = [(t * .040, -.004, .012), (t * .073, -.004, -.018), (t * .090, -.013, -.070)]
    bones = [("palm", (0, 0, .07), (0, 0, -.02), None, .036), ("index1", *idx[:2], "palm", .026), ("index2", *idx[1:], "index1", .024), ("outer1", *out[:2], "palm", .026), ("outer2", *out[1:], "outer1", .024), ("thumb1", *th[:2], "palm", .026), ("thumb2", *th[1:], "thumb1", .023)]
    ad = bpy.data.armatures.new("Rig" + nm); ad["ape"] = 1; rg = bpy.data.objects.new("Rig" + nm, ad); sc.collection.objects.link(rg); rg.location = ob.location; vl = bpy.context.view_layer; vl.update()
    for o in [o for o in vl.objects if o]: o.select_set(False)
    rg.select_set(True); vl.objects.active = rg
    with ops_ctx(rg):
        bpy.ops.object.mode_set(mode='EDIT')
        for k, h, e, par, _ in bones:
            eb = ad.edit_bones.new(k); eb.head = b(h); eb.tail = b(e)
            if par: eb.parent = ad.edit_bones[par]
        bpy.ops.object.mode_set(mode='OBJECT')
    co = np.array([v.co[:] for v in ob.data.vertices]); D = []
    for k, h, e, par, rad in bones:
        h, e = np.array(b(h)), np.array(b(e)); d = e - h; u = ((co - h) @ d / (d @ d)).clip(0, 1); D.append(np.linalg.norm(co - h - u[:, None] * d, axis=1) - rad)
    D = np.array(D); w = np.exp(-(D - D.min(0)) / .006); w[w < .05] = 0; w /= w.sum(0)
    for i, bn in enumerate(bones):
        g = ob.vertex_groups.new(name=bn[0])
        for v in np.nonzero(w[i])[0]: g.add([int(v)], float(w[i, v]), 'REPLACE')
    ob.location = (0, 0, 0); ob.parent = rg; ob.modifiers.new("Armature", 'ARMATURE').object = rg
rig_hand("HandL", -1); rig_hand("HandR", 1)
