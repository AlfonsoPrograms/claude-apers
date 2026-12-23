"""Dreamcore house, button objects and textures. Everything shares one material:
vertex colour = paint (alpha 0 = also multiplied by the house colour), UV = metres, UV2 = (tile number, 1 when indoors).
Writes models/dream/*.png and models/dream/dream_props.glb. Positions in Godot axes, front is +z."""
import sys, importlib
ROOT = globals().get("ROOT", "C:/GodotProjects/vr-test")
sys.path.insert(0, ROOT + "/art/blender"); import apelib; importlib.reload(apelib); from apelib import *
OUT = ROOT + "/models/dream/"; sc = new_scene("DreamProps"); RG = np.random.default_rng(3)
PLAIN, SIDING, SHINGLE, PAPER, BOARDS, CHECK, STATIC, DOTS, TILE = range(9)
def save(name, a):
    h, w = a.shape[:2]; im = bpy.data.images.get(name) or bpy.data.images.new(name, w, h, alpha=True)
    if tuple(im.size) != (w, h): bpy.data.images.remove(im); im = bpy.data.images.new(name, w, h, alpha=True)
    if a.shape[2] == 3: a = np.concatenate([a, np.ones((h, w, 1))], 2)
    im.alpha_mode = 'CHANNEL_PACKED'; im.pixels.foreach_set(np.clip(a[::-1], 0, 1).astype(np.float32).ravel()); im.update(); im.filepath_raw = OUT + name; im.file_format = 'PNG'; im.save(); return im

# ---------------------------------------------------------------- textures (row 0 is the top)
n = 32; Y, X = np.mgrid[0:n, 0:n]; g = lambda v: np.repeat(v[..., None], 3, 2); grain = lambda a: 1 - a * RG.random((n, n)).round(1)
T = [None] * 9
T[PLAIN] = g(grain(.07)); T[SIDING] = g(grain(.05) * np.where(Y % 8 == 7, .72, np.where(Y % 8 == 0, 1, .94)))
off = np.where((Y // 8) % 2 == 0, 0, 4); T[SHINGLE] = g(grain(.10) * np.where((Y % 8 == 7) | ((X + off) % 8 == 0), .66, 1) * (.88 + .12 * RG.random((5, 5))[(Y // 8) % 4, ((X + off) // 8) % 4]))
p = g(grain(.03) * np.where((X // 8) % 2 == 0, 1, .93))
for cx, cy in ((4, 6), (20, 22)):
    for dx, dy, c in ((0, 0, (1, .85, .35)), (1, 0, (.98, .62, .70)), (-1, 0, (.98, .62, .70)), (0, 1, (.98, .62, .70)), (0, -1, (.98, .62, .70)), (0, 2, (.55, .75, .5)), (0, 3, (.55, .75, .5)), (1, 3, (.55, .75, .5))): p[cy + dy, cx + dx] = c
T[PAPER] = p; T[BOARDS] = g(grain(.10) * np.where(X % 8 == 0, .62, .86 + .14 * RG.random(4)[(X // 8) % 4]) * np.where(((Y + (X // 8) * 13) % 32) == 0, .7, 1))
T[CHECK] = g(grain(.05) * np.where((X // 16 + Y // 16) % 2 == 0, 1, .55)); T[STATIC] = g(RG.random((n, n)).round(1) * .8 + .1)
T[DOTS] = np.where((np.hypot(X % 16 - 7.5, Y % 16 - 7.5) < 4)[..., None], np.array([.95, .45, .55]), g(grain(.04))); T[TILE] = g(grain(.05) * np.where((X % 8 == 0) | (Y % 8 == 0), .74, 1))
save("tiles.png", np.concatenate(T, 0))
m = 64; low = lambda k: np.kron(RG.random((m // k, m // k)), np.ones((k, k))); v = .5 * low(8) + .3 * low(4) + .5 * RG.random((m, m)); v = (v / v.max()).round(1); save("grass.png", np.stack([.30 + .16 * v, .60 + .20 * v, .20 + .10 * v], 2))
W, H = 768, 192; sky = np.zeros((H, W, 4)); y2, x2 = np.mgrid[0:H, 0:W]                                 # toy clouds: puffs on a flat base
for i in range(15):
    cx, base, s = (i + RG.random() * .7) * W / 15, 100 + 62 * RG.random() ** .8, 6 + 11 * RG.random(); N = RG.integers(5, 9)
    for j in range(N):
        u = (j / (N - 1) - .5) * 2; r = s * (1.05 - .6 * abs(u)) * (.8 + .4 * RG.random()); px = cx + u * s * 2.7; d = np.abs(x2 - px); d = np.minimum(d, W - d)
        q = (np.hypot(d, y2 - (base - r * .6)) < r) & (y2 <= base); light = np.clip((base - y2) / (s * 1.7), 0, 1); c = (.80 + .20 * light).round(1)[..., None] * np.array([1, 1, 1]) * np.array([.98, .99, 1.02]); sky[q, :3] = np.maximum(sky[q, :3], c[q]); sky[q, 3] = 1
save("clouds.png", sky)
def face(sad):
    k = 24; yy, xx = np.mgrid[0:k, 0:k]; r = np.hypot(xx - 11.5, yy - 11.5); a = np.zeros((k, k, 3)) + (np.array([.99, .84, .16]) if not sad else np.array([.62, .60, .56])); a[r > 10.3] *= .72; ink = (.12, .07, .05)
    a[(np.abs(yy - 8) < 2.2) & (np.abs(np.abs(xx - 11.5) - 4) < 1.1)] = ink; my = 12.8 if not sad else 20.5; q = np.hypot(xx - 11.5, yy - my); a[(np.abs(q - 5.2) < .9) & ((yy > my + 1) if not sad else (yy < my - 1))] = ink; return a
save("smile.png", np.concatenate([face(False), face(True)], 1))
mo = np.zeros((32, 32, 4)); yy, xx = np.mgrid[0:32, 0:32]; r = np.hypot(xx - 15.5, yy - 15.5); mo[r < 15] = (.93, .92, .84, 1); mo[(r < 15) & (RG.random((32, 32)) < .22)] = (.85, .84, .78, 1)
save("moon.png", mo); k = np.zeros((32, 32, 4)); d = np.hypot(xx - 15.5, yy - 13); k[(np.abs(d - 9) < 1.2) & (yy > 16)] = (.10, .06, .10, 1); k[(np.abs(yy - 11) < 2.4) & (np.abs(np.abs(xx - 15.5) - 5) < 1.4)] = (.10, .06, .10, 1); save("moon_face.png", k)

# ---------------------------------------------------------------- geometry
def lin(c): return tuple(x / 12.92 if x <= .04045 else ((x + .055) / 1.055) ** 2.4 for x in c)
WHITE, CREAM, RED, WOOD, BLUE, PINK, GREY, INK, YEL, MINT = (.96, .95, .92), (.97, .92, .74), (.80, .30, .24), (.62, .42, .27), (.40, .62, .85), (.97, .66, .75), (.62, .63, .66), (.10, .09, .11), (.98, .82, .25), (.62, .86, .74)
class Kit:
    def __init__(s): s.v, s.f, s.uv, s.t, s.c = [], [], [], [], []; s.inside = 0; s.M = Matrix.Identity(4)
    def quad(s, pts, uvs, tile, col, tint=False):
        i = len(s.v); s.v += [b(s.M @ Vector(p)) for p in pts]; s.f.append(tuple(range(i, i + len(pts)))); s.uv += uvs; s.t += [(tile, 1 - s.inside)] * len(pts); s.c += [(*lin(col), 0. if tint else 1.)] * len(pts)
    def box(s, c, d, tile=PLAIN, col=WHITE, rot=None, tint=False, skip="", over={}):
        """over: {face: (tile, colour, tint, inside)}. Faces are named x X y Y z Z, capital = positive side"""
        old = s.M; h = Vector(d) / 2; s.M = old @ Matrix.Translation(c) @ (Euler([math.radians(a) for a in rot]).to_matrix().to_4x4() if rot else Matrix.Identity(4))
        for k, (a, sg, u, w) in {"X": (0, 1, 2, 1), "x": (0, -1, 2, 1), "Y": (1, 1, 0, 2), "y": (1, -1, 0, 2), "Z": (2, 1, 0, 1), "z": (2, -1, 0, 1)}.items():
            if k in skip: continue
            P = []
            for (p, q) in ((-1, -1), (1, -1), (1, 1), (-1, 1)): e = [0, 0, 0]; e[a] = sg * h[a]; e[u] = p * h[u]; e[w] = q * h[w]; P.append(Vector(e))
            nr = (P[1] - P[0]).cross(P[2] - P[0]); UV = [(p[u] + c[u], p[w] + c[w]) for p in P]
            if nr[a] * sg < 0: P.reverse(); UV.reverse()
            tl, cl, tn, ins = over.get(k, (tile, col, tint, s.inside)); z = s.inside; s.inside = ins; s.quad(P, UV, tl, cl, tn); s.inside = z
        s.M = old
    def cyl(s, c, r, h, col, n=12, tile=PLAIN, r2=None, rot=None, bottom=False):
        old = s.M; r2 = r if r2 is None else r2; s.M = old @ Matrix.Translation(c) @ (Euler([math.radians(a) for a in rot]).to_matrix().to_4x4() if rot else Matrix.Identity(4)); A = [2 * math.pi * i / n for i in range(n + 1)]; P = lambda a, q, y: (q * math.sin(a), y, q * math.cos(a))
        for i in range(n): u0, u1 = A[i] * r, A[i + 1] * r; s.quad([P(A[i], r, -h / 2), P(A[i + 1], r, -h / 2), P(A[i + 1], r2, h / 2), P(A[i], r2, h / 2)], [(u0, 0), (u1, 0), (u1, h), (u0, h)], tile, col)
        if r2 > .001: s.quad([P(a, r2, h / 2) for a in A[:-1]], [(r2 * math.sin(a), r2 * math.cos(a)) for a in A[:-1]], tile, col)
        if bottom: s.quad([P(a, r, -h / 2) for a in A[-2::-1]], [(0, 0)] * n, tile, col)
        s.M = old
    def done(s, name, smooth=False):
        me = bpy.data.meshes.new(name); me["ape"] = 1; me.from_pydata(s.v, [], s.f)
        for nme, src in (("UVMap", s.uv), ("Tile", s.t)): l = me.uv_layers.new(name=nme); l.data.foreach_set("uv", np.array(src, float).ravel())
        ca = me.color_attributes.new("Paint", 'FLOAT_COLOR', 'CORNER'); ca.data.foreach_set("color", np.array(s.c, np.float32).ravel()); me.color_attributes.active_color = ca; me.color_attributes.render_color_index = 0
        for q in me.polygons: q.use_smooth = smooth
        o = bpy.data.objects.new(name, me); sc.collection.objects.link(o); print(name, sum(len(f) - 2 for f in s.f), "tris"); return o

def chair(k, x, z, turn, s=1.0, col=WOOD, seat=PINK):
    old = k.M; k.M = old @ Matrix.Translation((x, 0, z)) @ Matrix.Rotation(math.radians(turn), 4, 'Y') @ Matrix.Scale(s, 4)
    k.box((0, .45, 0), (.44, .05, .44), PLAIN, seat)
    for a in (-.19, .19):
        for c in (-.19, .19): k.box((a, .21, c), (.05, .43, .05), PLAIN, col)
        k.box((a, .72, -.19), (.05, .5, .05), PLAIN, col)
    k.box((0, .86, -.19), (.44, .16, .04), PLAIN, col); k.M = old

# ---- the house: 8 x 7 m, always the same inside
k = Kit(); HW, HD, HH, TH = 4.0, 3.5, 3.0, .2; inn = (PAPER, CREAM, False, 1)
def wall(axis, at, lo, hi, holes, out, inner_face, outer=True):
    """a wall along x (axis 0) or z (axis 2) with rectangular holes (from, to, bottom, top)"""
    def part(a, c, y0, y1):
        if c - a < .001 or y1 - y0 < .001: return
        mid, ln = (a + c) / 2, c - a; pos = [at, (y0 + y1) / 2, at]; pos[axis] = mid; d = [TH, y1 - y0, TH]; d[axis] = ln
        k.box(pos, d, PLAIN, WHITE, over={out: (SIDING, WHITE, True, 0) if outer else inn, inner_face: inn})
    x = lo
    for (a, c, y0, y1) in sorted(holes): part(x, a, 0, HH); part(a, c, 0, y0); part(a, c, y1, HH); x = c
    part(x, hi, 0, HH)
win = lambda c, w=1.4: (c - w / 2, c + w / 2, .5, 1.9)
F, S1, S2, BK = [win(-2.4), (-.65, .65, 0, 2.2), win(2.4)], [win(1.4)], [win(1.4), win(-2.1, 1.2)], [win(-2.2)]
wall(0, HD - TH / 2, -HW, HW, F, "Z", "z"); wall(0, -HD + TH / 2, -HW, HW, BK, "z", "Z"); wall(2, HW - TH / 2, -HD + TH, HD - TH, S1, "X", "x"); wall(2, -HW + TH / 2, -HD + TH, HD - TH, S2, "x", "X")
wall(0, -.7, -HW + TH, HW - TH, [(1.3, 2.6, 0, 2.2)], "Z", "z", outer=False)
def frame(axis, at, c, w, y0=.5, y1=1.9, bars=True):
    for (p, y, d1, d2) in ((c, y0, w + .16, .09), (c, y1, w + .16, .09), (c - w / 2, (y0 + y1) / 2, .09, y1 - y0), (c + w / 2, (y0 + y1) / 2, .09, y1 - y0)) + (((c, (y0 + y1) / 2, w, .05), (c, (y0 + y1) / 2, .05, y1 - y0)) if bars else ()):
        pos = [at, y, at]; pos[axis] = p; d = [.28 if d2 > .06 and d1 > .06 else .06, d2, .28 if d2 > .06 and d1 > .06 else .06]; d[axis] = d1; k.box(pos, d, PLAIN, WHITE)
frame(0, HD - .1, -2.4, 1.4); frame(0, HD - .1, 2.4, 1.4); frame(0, -HD + .1, -2.2, 1.4); frame(2, HW - .1, 1.4, 1.4); frame(2, -HW + .1, 1.4, 1.4); frame(2, -HW + .1, -2.1, 1.2)
for x in (-.70, .70): k.box((x, 1.1, HD - .1), (.1, 2.2, .3), PLAIN, WHITE)
k.box((0, 2.25, HD - .1), (1.5, .1, .3), PLAIN, WHITE)
k.box((0, -.3, 0), (2 * HW, .6, 2 * HD), PLAIN, GREY, skip="Y"); k.inside = 1; k.box((0, -.05, 0), (2 * HW - .3, .1, 2 * HD - .3), BOARDS, (.80, .60, .42), skip="yxXzZ"); k.box((0, HH + .05, 0), (2 * HW - .3, .1, 2 * HD - .3), PLAIN, WHITE, skip="YxXzZ"); k.inside = 0
k.box((0, -.05, HD - .1), (1.3, .1, .22), PLAIN, WHITE, skip="yxX"); k.box((0, -.3, HD + .75), (2.6, .6, 1.5), BOARDS, (.88, .86, .80))
for s in (-1, 1): k.box((s * 1.2, 1.3, HD + 1.4), (.12, 2.6, .12), PLAIN, WHITE)
k.box((0, 2.66, HD + .8), (2.9, .1, 1.7), SHINGLE, RED, rot=(8, 0, 0))
RH, OV = 2.3, .5; sl = RH / HD                                                 # roof, ridge along x
for s in (-1, 1):
    e = HD + OV; y0, L = HH - OV * sl, math.hypot(e, e * sl); q = [(-HW - OV, y0, s * e), (HW + OV, y0, s * e), (HW + OV, HH + RH, 0), (-HW - OV, HH + RH, 0)]; uv = [(0, 0), (2 * HW + 1, 0), (2 * HW + 1, L), (0, L)]
    top = [(x, y + .14, z) for x, y, z in q]
    if s > 0: k.quad(top, uv, SHINGLE, RED); k.quad(q[::-1], uv, PLAIN, WHITE); k.quad([q[0], q[1], top[1], top[0]], [(0, 0), (9, 0), (9, .14), (0, .14)], PLAIN, WHITE)
    else: k.quad(top[::-1], uv[::-1], SHINGLE, RED); k.quad(q, uv, PLAIN, WHITE); k.quad([top[0], top[1], q[1], q[0]], [(0, 0), (9, 0), (9, .14), (0, .14)], PLAIN, WHITE)
    x = s * HW; g3 = [(x, HH, HD), (x, HH, -HD), (x, HH + RH, 0)]; k.quad(g3 if s > 0 else g3[::-1], [(HD, 0), (-HD, 0), (0, RH)][::s], SIDING, WHITE, True)
    for t in (-1, 1):
        r = [(s * (HW + OV), y0, t * e), (s * (HW + OV), HH + RH, 0), (s * (HW + OV), HH + RH + .14, 0), (s * (HW + OV), y0 + .14, t * e)]; k.quad(r if s * t > 0 else r[::-1], [(0, 0), (4, 0), (4, .1), (0, .1)], PLAIN, WHITE)
k.box((2.4, HH + 1.9, -1.2), (.6, 1.6, .6), CHECK, (.75, .42, .35))
k.inside = 1                                                                    # ---- furniture that makes no sense
k.box((-1.2, .012, 1.4), (3.0, .024, 2.2), DOTS, WHITE, skip="y")
k.box((-3.15, .30, .15), (.95, .32, .95), PLAIN, MINT); k.box((-3.15, .75, .52), (.95, .75, .22), PLAIN, MINT)             # armchair facing the wall
for s in (-1, 1): k.box((-3.15 + s * .41, .5, .1), (.16, .32, .85), PLAIN, (.55, .78, .67))
k.box((3.2, .3, 1.0), (.7, .6, .9), PLAIN, WOOD); k.box((3.2, .88, 1.0), (.55, .52, .62), PLAIN, INK); k.box((2.92, .88, 1.0), (.02, .40, .48), STATIC, WHITE)
chair(k, .0, -2.7, 180, 1.0, WOOD, YEL)
k.box((-2.9, .22, -2.35), (1.3, .3, 1.9), PLAIN, WOOD); k.box((-2.9, .43, -2.35), (1.2, .16, 1.85), DOTS, WHITE); k.box((-2.9, .56, -3.0), (.7, .12, .38), PLAIN, WHITE)
for i in range(4): k.box((3.45, .3 + i * .19, -2.9 + i * .05), (.5, .18, .4), PLAIN, (PINK, BLUE, YEL, MINT)[i], rot=(0, i * 17, 0))
k.box((-.6, 1.75, -.585), (.7, .7, .03), PLAIN, WOOD); k.box((-.6, 1.75, -.568), (.6, .6, .01), PLAIN, YEL)
for x, y, w, h in ((-.72, 1.85, .06, .13), (-.48, 1.85, .06, .13), (-.6, 1.58, .22, .05), (-.75, 1.62, .06, .06), (-.45, 1.62, .06, .06)): k.box((x, y, -.560), (w, h, .01), PLAIN, INK)
k.cyl((0, HH - .06, 1.3), .22, .12, (1., .93, .72), 10, rot=(180, 0, 0)); k.inside = 0; k.done("House")

# ---- five familiar things that should not be here
k = Kit(); k.box((0, .04, 0), (1.7, .16, 1.1), PLAIN, WHITE)
for s in (-1, 1): k.box((s * .56, 1.2, 0), (.12, 2.3, .22), PLAIN, WHITE)
k.box((0, 2.34, 0), (1.36, .14, .26), PLAIN, WHITE); k.box((0, 1.2, 0), (1.0, 2.15, .07), PLAIN, BLUE)
for y, h in ((1.72, .75),):
    for s in (-1, 1):
        for z in (-.04, .04): k.box((s * .23, y, z), (.32, h, .015), PLAIN, (.48, .70, .92))
for z in (-.075, .075): k.box((.40, .95, z), (.07, .07, .08), PLAIN, YEL)
k.done("Door")
k = Kit(); k.box((0, .30, 0), (1.7, .60, 1.05), DOTS, WHITE); k.cyl((0, .69, 0), .34, .18, PINK, 14); k.cyl((0, .785, 0), .35, .03, WHITE, 14); k.cyl((0, .86, -.10), .20, .14, WHITE, 12)
for i in range(3): k.cyl((-.10 + i * .10, .99, -.16), .012, .13, (BLUE, YEL, PINK)[i], 5)
for x, z, t in ((-1.25, 0, 90), (1.25, .05, -90), (.45, -.95, 0), (-.5, -.95, 8)): chair(k, x, z, t, .85, WHITE, (PINK, MINT, YEL, BLUE)[int(x * 3) % 4])
for x, z in ((-.62, .25), (.62, .2), (.5, -.35)): k.cyl((x, .605, z), .12, .012, WHITE, 10); k.cyl((x, .70, z), .055, .17, (PINK, YEL, BLUE)[int(z * 10) % 3], 8, r2=.001)
k.box((-.95, .16, .85), (.34, .32, .34), PLAIN, MINT, rot=(0, 25, 0)); k.box((-.95, .16, .85), (.35, .33, .07), PLAIN, RED, rot=(0, 25, 0)); k.done("Cake")
k = Kit(); k.box((0, .50, -.1), (1.25, .95, .7), PLAIN, WOOD); k.box((-.08, .55, .255), (.96, .72, .02), PLAIN, INK); k.box((-.08, .55, .268), (.86, .62, .01), STATIC, WHITE)
for i in range(2): k.cyl((.50, .72 - i * .15, .27), .045, .04, GREY, 8, rot=(90, 0, 0))
for s in (-1, 1): k.cyl((s * .16, 1.28, -.1), .010, .68, GREY, 5, rot=(0, 0, -s * 24))
for s in (-1, 1): k.box((s * .5, .02, -.1), (.08, .08, .5), PLAIN, INK)
k.box((.1, .28, 2.1), (.95, .34, .9), PLAIN, PINK); k.box((.1, .70, 2.48), (.95, .75, .22), PLAIN, PINK)
for s in (-1, 1): k.box((.1 + s * .41, .48, 2.05), (.16, .32, .85), PLAIN, (.85, .52, .62))
k.done("TV")
k = Kit()
for s in (-1, 1):
    for t in (-1, 1): k.cyl((s * 1.9, 1.2, t * .5), .05, 2.6, RED, 7, rot=(-t * 22, 0, 0))
k.cyl((0, 2.38, 0), .05, 3.9, RED, 7, rot=(0, 0, 90))
for cx in (-.9, .9):
    for s in (-1, 1): k.box((cx + s * .24, 1.42, 0), (.022, 1.92, .022), PLAIN, GREY)
    k.box((cx, .46, 0), (.56, .05, .26), PLAIN, YEL if cx < 0 else BLUE)
k.box((.9, .74, -.06), (.44, .50, .05), PLAIN, WHITE); k.done("Swing")
k = Kit(); k.cyl((0, .05, 0), .32, .10, GREY, 10); k.box((0, .85, -.12), (.10, 1.6, .10), PLAIN, GREY); k.box((0, 1.05, 0), (.62, .95, .22), PLAIN, BLUE); k.box((0, 1.62, .05), (.80, .20, .50), PLAIN, WHITE); k.box((0, 1.62, .305), (.72, .14, .01), PLAIN, YEL)
for s in (-1, 1): k.box((s * .37, 1.10, .05), (.04, .98, .42), PLAIN, WHITE)
k.box((-.22, 1.36, .13), (.07, .07, .06), PLAIN, INK); k.box((.13, 1.38, .115), (.22, .12, .01), PLAIN, INK)
P0 = [(-.22, 1.30, .14), (-.27, 1.0, .18), (-.25, .72, .2), (-.20, .52, .2)]
for a, c in zip(P0, P0[1:]): a, c = Vector(a), Vector(c); d = c - a; k.box((a + c) / 2, (.018, d.length, .018), PLAIN, INK, rot=(math.degrees(math.atan2(-d.z, -d.y)) * -1, 0, math.degrees(math.atan2(d.x, -d.y))))
k.box((-.20, .40, .2), (.055, .26, .05), PLAIN, INK); k.box((-.20, .51, .225), (.075, .075, .06), PLAIN, INK); k.box((-.20, .29, .225), (.075, .075, .06), PLAIN, INK); k.done("Phone")
# ---- the smile button: a dome whose UV is the face, and its balloon
def dome(name, r, h, rings=3, n=16):
    k = Kit(); P = lambda q, a: (r * math.sin(q) * math.sin(a), r * math.sin(q) * math.cos(a), h * math.cos(q)); U = lambda p: (.25 + p[0] / r * .25, .5 + p[1] / r * .5)
    for i in range(rings):
        q0, q1 = (i / rings) * math.pi / 2, ((i + 1) / rings) * math.pi / 2
        for j in range(n):
            a0, a1 = 2 * math.pi * j / n, 2 * math.pi * (j + 1) / n; q = [P(q0, a0), P(q1, a0), P(q1, a1), P(q0, a1)]; q = q[1:] if i == 0 else q; q = q[::-1]; k.quad(q, [U(p) for p in q], 0, WHITE)
    o = k.done(name, True); bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.0005); bm.to_mesh(o.data); bm.free()
dome("Smile", .19, .07)
k = Kit(); RI, N = 7, 12; prof = [(0, -.80)] + [(.62 * math.sin(math.pi * (i / RI)) ** .8 * (1.0 if i > RI / 2 else .92), -.72 * math.cos(math.pi * i / RI)) for i in range(1, RI)] + [(0, .74)]
for (r0, y0), (r1, y1) in zip(prof, prof[1:]):
    for j in range(N):
        a0, a1 = 2 * math.pi * j / N, 2 * math.pi * (j + 1) / N; q = [(r0 * math.sin(a0), y0, r0 * math.cos(a0)), (r0 * math.sin(a1), y0, r0 * math.cos(a1)), (r1 * math.sin(a1), y1, r1 * math.cos(a1)), (r1 * math.sin(a0), y1, r1 * math.cos(a0))]
        q = q[1:] if False else ([q[0], q[2], q[3]] if r0 == 0 else [q[0], q[1], q[2]] if r1 == 0 else q); k.quad(q, [(0, 0)] * len(q), 0, WHITE)
o = k.done("Balloon", True); bm = bmesh.new(); bm.from_mesh(o.data); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.0005); bm.to_mesh(o.data); bm.free()
k = Kit()
for s in (-1, 1): k.box((s * .75, .45, 0), (.09, .9, .09), PLAIN, WHITE)
k.box((0, .80, .05), (1.9, .85, .05), BOARDS, (.93, .90, .82)); k.done("Sign")
k = Kit(); k.inside = 1; k.M = Matrix.Identity(4); w, h = 6., 2.8                # ---- the room you wait in while you are asleep
for s in (-1, 1): k.box((s * (w / 2 + .1), h / 2, 0), (.2, h, w), TILE, (.80, .92, .90)); k.box((0, h / 2, s * (w / 2 + .1)), (w + .4, h, .2), TILE, (.80, .92, .90))
k.box((0, -.1, 0), (w, .2, w), CHECK, (.95, .80, .84)); k.box((0, h + .1, 0), (w, .2, w), PLAIN, WHITE); k.box((-1.9, .22, -1.9), (1.3, .3, 1.9), PLAIN, WHITE); k.box((-1.9, .43, -1.9), (1.2, .16, 1.85), DOTS, WHITE); k.box((-1.9, .56, -2.6), (.7, .12, .38), PLAIN, WHITE)
k.box((1.9, 1.1, -w / 2 + .03), (1.0, 2.2, .06), PLAIN, BLUE); k.box((2.25, .95, -w / 2 + .1), (.07, .07, .08), PLAIN, YEL); chair(k, 1.6, 1.4, 215, 1., WHITE, YEL); k.done("SleepRoom")
obs = [o for o in sc.objects]
for o in obs: o.select_set(True)
with bpy.context.temp_override(window=bpy.context.window_manager.windows[0], scene=sc, active_object=obs[0], selected_objects=obs):
    bpy.ops.export_scene.gltf(filepath=OUT + "dream_props.glb", use_selection=True, use_active_scene=True, export_materials='PLACEHOLDER', export_yup=True, export_animations=False, export_vertex_color='ACTIVE', export_active_vertex_color_when_no_material=True)
for i, o in enumerate(obs): o.location.x = i * 9                                # spread out so they can be looked at in Blender
