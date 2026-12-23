"""Smiler animations, at half size. rot = degrees around Godot axes (+x leans forward, +y turns to its left, +z tilts), loc = metres."""
from math import sin, cos, pi
rig = bpy.data.objects["SmilerRig"]; SIDES = ((1, ".L"), (-1, ".R"))
def smooth(t): t = min(max(t, 0), 1); return t * t * (3 - 2 * t)
def tremor(t, a): return a * (sin(t * 47) + .6 * sin(t * 71 + 1))
def step(ph, S, duty, lift):
    ph %= 1
    if ph < duty: return S * (.5 - ph / duty), 0
    u = (ph - duty) / (1 - duty); return S * (-.5 + smooth(u)), lift * sin(u * pi)
def mix(A, B, t):
    r = [{}, {}]
    for i in (0, 1):
        for k in set(A[i]) | set(B[i]): u, v = A[i].get(k, (0, 0, 0)), B[i].get(k, (0, 0, 0)); r[i][k] = tuple(x + (y - x) * t for x, y in zip(u, v))
    return r

def stand(p):                       # arms hanging dead, only just breathing
    br = sin(2 * pi * p); return {"chest": (2 - .8 * br, 0, 0), "neck": (4, 0, 0), "head": (-2, 0, 5)}, {"hips": (0, -.012, 0)}
def stare(p):                       # the head slowly tips over to one side, waits, and rights itself
    a = 2 * pi * p; k = smooth(sin(a - .8) * 1.6 + .5); rot, loc = stand(p * 2); rot["neck"] = (10 * k, 0, 14 * k); rot["head"] = (6 * k, 0, 5 + 38 * k)
    for s, k2 in SIDES: rot["fingers" + k2] = (-10 * max(0, sin(a * 4 + s)), 0, 0)
    return rot, loc
def wave(p):                        # a slow, friendly wave
    a = 2 * pi * p; rot, loc = stand(p); rot["head"] = (0, 0, 16); w = sin(a * 2)
    loc["hand_ik.L"] = (.17 + .07 * w, 1.10, .10); rot["hand_ik.L"] = (-172, 0, -16 * w); rot["fingers.L"] = (0, 0, -6 * w); return rot, loc
def quad(p, S, duty, lift, off, hz, fz, low, back, pitch):
    rot = {}; loc = {"hips": (0, low, back)}
    for s, k in SIDES:
        z, y = step(p + off["h" + k], S, duty, lift); u = y / max(lift, .01); loc["hand_ik" + k] = (s * .10, -.315 + y, hz + z); rot["hand_ik" + k] = (10 + 45 * u, 0, 0); rot["fingers" + k] = (-88 + 60 * u, 0, 0)
        z, y = step(p + off["f" + k], S, duty, lift); u = y / max(lift, .01); loc["foot_ik" + k] = (s * .10, y, fz + z); rot["foot_ik" + k] = (55 * u, 0, 0)
    rot.update({"hips": (pitch, 0, 0), "spine": (6, 0, 0), "chest": (8, 0, 0)}); return rot, loc
def creep(p):                       # 2 m/s at full size: spider-slow on all fours, face always level
    a = 2 * pi * p; rot, loc = quad(p, .70, .7, .12, {"h.L": 0, "f.R": .12, "h.R": .5, "f.L": .62}, .62, -.10, -.22, -.15, 62)
    rot["chest"] = (8, 0, 5 * sin(a)); rot["hips"] = (62, 0, 5 * sin(a)); rot["neck"] = (-34, 0, 0); rot["head"] = (-44, 0, 12 * sin(a)); return rot, loc
def sprint(p):                      # 23 m/s at full size: a flailing gallop with the face locked on you
    a = 2 * pi * p; g = sin(a - .4); rot, loc = quad(p, 1.12, .32, .26, {"h.L": 0, "h.R": .16, "f.L": .46, "f.R": .60}, .55, -.16, -.22, -.15, 62)
    loc["hips"] = (0, -.22 + .10 * g, -.15); rot["hips"] = (64 + 15 * g, 0, 6 * sin(a)); rot["spine"] = (6 - 14 * g, 0, 0); rot["chest"] = (8 - 10 * g, 0, -9 * sin(a)); rot["neck"] = (-34 + 6 * g, 0, 0); rot["head"] = (-44 + 3 * g, 0, 9 * sin(a * 2)); return rot, loc
def unfold(t):                      # snaps its head up, then folds down on to all fours
    A = stand(0); A[0]["head"] = (tremor(t, 4), 0, 42 + tremor(t + 1, 9)); q = sprint(.1)
    if t < .5: return mix(stand(0), A, smooth(t / .1))
    return mix(A, q, smooth((t - .5) / .4))
def lunge(t):                       # both hands reach past you
    A = sprint(.2); C = quad(.2, .1, .7, 0, {"h.L": 0, "f.R": 0, "h.R": 0, "f.L": 0}, .7, 0, -.20, .05, 44); C[0]["neck"] = (-26, 0, 0); C[0]["head"] = (-34 + tremor(t, 3), 0, 22 + tremor(t + 1, 7))
    for s, k in SIDES: C[1]["hand_ik" + k] = (s * .12, .34, .78); C[0]["hand_ik" + k] = (-85, s * -18, 0); C[0]["fingers" + k] = (30 + tremor(t + s, 8), 0, 0)
    return mix(A, C, smooth(t / .14))
def peek(p):                        # folded in half to bring its face down to a window
    a = 2 * pi * p; br = sin(a); tilt = 30 * sin(a)
    rot = {"hips": (56, 0, 0), "spine": (24, 0, 0), "chest": (20 - br, 0, 0), "neck": (-26, 0, tilt * .3), "head": (-72, 0, tilt * .7)}; loc = {"hips": (0, -.36, -.34)}
    for s, k in SIDES: loc["hand_ik" + k] = (s * .12, .34, .42); rot["hand_ik" + k] = (-165, 0, 0); rot["fingers" + k] = (-16 * max(0, sin(a * 3 + s)), 0, 0); loc["foot_ik" + k] = (s * .03, 0, .02)
    return rot, loc
A = {"stand": (4, stand, 4, True), "stare": (7, stare, 3, True), "wave": (3, wave, 2, True), "creep": (.98, creep, 2, True), "sprint": (.3, sprint, 1, True), "unfold": (.95, unfold, 1, False), "lunge": (.8, lunge, 1, False), "peek": (5, peek, 3, True)}
for n, (T, fn, st, lp) in A.items(): bake_action(rig, "smiler_" + n, T, fn, st, lp)
rig.animation_data.action = bpy.data.actions["smiler_stand"]; bpy.context.scene.frame_end = 120
