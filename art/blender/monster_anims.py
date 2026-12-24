"""Monster animations. rot = degrees around Godot axes (+x nods/leans forward, +y turns to its left, +z tilts), loc = metres."""
from math import sin, cos, pi
rig = bpy.data.objects["MonsterRig"]; RD = math.radians
for pb in rig.pose.bones: pb.rotation_mode = 'QUATERNION'
REST = {k.name: k.bone.matrix_local.to_3x3() for k in rig.pose.bones}
def smooth(t): t = min(max(t, 0), 1); return t * t * (3 - 2 * t)
def action(name, T, fn, step=2, loop=True):
    old = bpy.data.actions.get(name)
    if old: bpy.data.actions.remove(old)
    act = bpy.data.actions.new(name); act["ape"] = 1; act.use_fake_user = True; rig.animation_data_create(); rig.animation_data.action = act; n = round(T * 30); prev = {}
    for f in sorted(set(list(range(0, n, step)) + [n])):
        rot, loc = fn((f / n) if loop else f / 30)
        for pb in rig.pose.bones:
            k = pb.name; M = REST[k]
            q = (M.inverted() @ _rot([RD(a) for a in rot.get(k, (0, 0, 0))]).to_3x3() @ M).to_quaternion()
            if k in prev and prev[k].dot(q) < 0: q.negate()
            prev[k] = q; pb.rotation_quaternion = q; pb.keyframe_insert("rotation_quaternion", frame=f, group=k)
            if k == "hips" or "_ik" in k: pb.location = M.inverted() @ b(loc.get(k, (0, 0, 0))); pb.keyframe_insert("location", frame=f, group=k)
    act.use_frame_range = True; act.frame_start = 0; act.frame_end = n; act.use_cyclic = loop
from apelib import _rot
def step(ph, S, duty, lift):       # one foot or hand: flat on the ground while it pushes, then lifted forward
    ph %= 1
    if ph < duty: return S * (.5 - ph / duty), 0
    u = (ph - duty) / (1 - duty); return S * (-.5 + smooth(u)), lift * sin(u * pi)
def tremor(t, a): return a * (sin(t * 47) + .6 * sin(t * 71 + 1))

def dormant(p):
    br = sin(2 * pi * p); rot = {"hips": (38, 0, 0), "spine": (26, 0, 0), "chest": (22 - 2.5 * br, 0, 3), "neck": (20, 0, 0), "head": (8 + 1.5 * br, 0, 14), "jaw": (4, 0, 0)}
    loc = {"hips": (0, -.47, -.14)}
    for s, k in ((1, ".L"), (-1, ".R")): loc["hand_ik" + k] = (-s * .13, -.33, .24 + .01 * s); rot["hand_ik" + k] = (-55, s * -35, 0); rot["fingers" + k] = (-35, 0, 0); loc["foot_ik" + k] = (s * .03, 0, .02)
    return rot, loc
def idle(p):
    a = 2 * pi * p; br = sin(a * 2); tilt = 34 * smooth((sin(a - .6) + .35) * 1.4)          # the head slowly rolls too far, then rights itself
    rot = {"hips": (12, 0, 2 * sin(a)), "spine": (12, 0, 0), "chest": (16 - 2 * br, 4 * sin(a), 0), "neck": (-4, 0, tilt * .3), "head": (-24, 0, tilt * .7), "jaw": (10 + 3 * br, 0, 0)}
    loc = {"hips": (.03 * sin(a), -.09 + .006 * br, 0)}
    for s, k in ((1, ".L"), (-1, ".R")): loc["hand_ik" + k] = (s * -.02, -.12 + .01 * br, .20); rot["hand_ik" + k] = (-6, 0, 0); rot["fingers" + k] = (-12 - 14 * smooth(sin(a * 3 + s)), 0, 0)
    return rot, loc
def walk(p):                        # 1.25 m/s at normal speed, with a limp
    a = 2 * pi * p; hitch = smooth(sin(a + .6)); rot = {"hips": (16, 7 * sin(a), 5 * sin(a)), "spine": (14, -5 * sin(a), 0), "chest": (20 + 5 * hitch, -9 * sin(a), -7 * sin(a)), "neck": (-6, 3 * sin(a), 0), "head": (-36 - 4 * hitch, 2 * sin(a), 9 + 8 * sin(a)), "jaw": (13 + 6 * hitch, 0, 0)}
    loc = {"hips": (.03 * sin(a), -.125 + .03 * cos(2 * a) - .035 * hitch, -.02)}
    for s, k, o in ((1, ".L", 0), (-1, ".R", .54)):
        z, y = step(p + o, .9, .6, .15 if s > 0 else .08); loc["foot_ik" + k] = (-s * .03, y, z); rot["foot_ik" + k] = (40 * y / .15 - 14 * max(z, 0) * 2 * (y > 0), 0, 0)
        w = sin(a + (pi if s > 0 else 0) - .5); loc["hand_ik" + k] = (s * -.01, -.17 + .05 * abs(w), .22 + .25 * w); rot["hand_ik" + k] = (-8 - 22 * w, 0, 0); rot["fingers" + k] = (-18 + 14 * w, 0, 0)
    return rot, loc
def quad(p, S, duty, lift, off, hz, low, pitch):
    rot = {}; loc = {"hips": (0, low, -.36)}
    for s, k in ((1, ".L"), (-1, ".R")):
        z, y = step(p + off["h" + k], S, duty, lift); loc["hand_ik" + k] = (s * .02, -.325 + y, hz + z); rot["hand_ik" + k] = (18 + 60 * y / max(lift, .01) * .6, 0, 0); rot["fingers" + k] = (92 - 60 * y / max(lift, .01), 0, 0)
        z, y = step(p + off["f" + k], S, duty, lift); loc["foot_ik" + k] = (s * .07, y, -.22 + z); rot["foot_ik" + k] = (55 * y / max(lift, .01), 0, 0)
    rot.update({"hips": (pitch, 0, 0), "spine": (8, 0, 0), "chest": (10, 0, 0)}); return rot, loc
def search(p):                      # 0.64 m/s: low, on all fours, head sweeping for you
    a = 2 * pi * p; q = p * 2; rot, loc = quad(q, .5, .65, .10, {"h.L": 0, "f.R": .08, "h.R": .5, "f.L": .58}, .42, -.27, 44)
    look = 52 * max(-1, min(1, 1.5 * sin(a))); tw = 6 * smooth(sin(a * 5) * 3 - 2)
    rot["chest"] = (10, look * .22, 5 * sin(a * 2)); rot["hips"] = (44, 0, 4 * sin(a * 2)); rot["neck"] = (-16, look * .3, 0); rot["head"] = (-38 + 5 * sin(a * 2), look * .55, look * .35 + tw); rot["jaw"] = (12 + 5 * sin(a * 4), 0, 0)
    return rot, loc
def chase(p):                       # 3.1 m/s: a bounding gallop, face level with a crouching player
    a = 2 * pi * p; rot, loc = quad(p, .85, .45, .17, {"h.L": 0, "h.R": .13, "f.L": .50, "f.R": .60}, .42, -.27, 50); g = sin(a - .4)
    loc["hips"] = (0, -.33 + .055 * g, -.50); rot["hips"] = (58 + 9 * g, 0, 3 * sin(a)); rot["spine"] = (8 - 9 * g, 0, 0); rot["chest"] = (10 - 7 * g, 0, -4 * sin(a)); rot["neck"] = (-22 + 3 * g, 0, 0); rot["head"] = (-54 + 4 * g, 0, 5 * sin(a)); rot["jaw"] = (34 + 9 * sin(a + 1), 0, 0)
    return rot, loc
def mix(A, B, t):
    r = [{}, {}]
    for i in (0, 1):
        for k in set(A[i]) | set(B[i]): u, v = A[i].get(k, (0, 0, 0)), B[i].get(k, (0, 0, 0)); r[i][k] = tuple(x + (y - x) * t for x, y in zip(u, v))
    return r
def reared(t):                      # full height, arms thrown wide, jaw unhinged
    rot = {"hips": (-4, 0, 0), "spine": (-10, 0, 0), "chest": (-14, 0, 0), "neck": (4, 0, tremor(t, 2)), "head": (6 + tremor(t, 2.5), 0, tremor(t + 1, 5)), "jaw": (62 + tremor(t, 3), 0, 0)}; loc = {"hips": (0, -.06, .02)}
    for s, k in ((1, ".L"), (-1, ".R")): loc["hand_ik" + k] = (s * .38, .62, .34); rot["hand_ik" + k] = (-100, 0, s * 38); rot["fingers" + k] = (-14 + tremor(t + s, 6), 0, 0); loc["foot_ik" + k] = (s * .10, 0, .14 * s)
    return rot, loc
def roar(t):
    if t < .10: return mix(walk(0), dormant(.25), .45 * smooth(t / .10))
    if t < .24: return mix(mix(walk(0), dormant(.25), .45), reared(t), smooth((t - .10) / .14))
    if t < .46: return reared(t)
    return mix(reared(t), chase(.55), smooth((t - .46) / .20))
def lunge(t, open_):
    rot, loc = chase(.2); loc = dict(loc); loc["hips"] = (0, -.40, -.66); rot["hips"] = (66, 0, 0); rot["neck"] = (-18, 0, 0); rot["head"] = (-62 + tremor(t, 3), 0, tremor(t + 1, 9)); rot["jaw"] = (open_, 0, 0)
    for s, k in ((1, ".L"), (-1, ".R")): loc["hand_ik" + k] = (-s * .06, .06, .56); rot["hand_ik" + k] = (-85, s * -25, 0); rot["fingers" + k] = (30, 0, 0)
    return rot, loc
def attack(t):
    if t < .12: return mix(chase(.2), lunge(t, 66), smooth(t / .12))
    if t < .60: return lunge(t, 66 if (t * 3.2) % 1 < .55 else 14)
    return mix(lunge(.6, 14), chase(.2), smooth((t - .6) / .25))
action("dormant", 4, dormant, 4); action("idle", 5, idle, 3); action("walk", 1.2, walk); action("search", 2.4, search); action("chase", .6, chase, 1)
action("roar", .66, roar, 1, False); action("attack", .85, attack, 1, False)
rig.animation_data.action = bpy.data.actions["idle"]; bpy.context.scene.frame_end = 150
