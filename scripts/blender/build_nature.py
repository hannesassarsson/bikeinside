"""Builds Pedly's trees, bushes, ferns, grass and rocks.

    python build_nature.py <out dir>        # writes foliage.png and nature.bin

First every spray of leaves or needles is modelled leaf by leaf and rendered to a tile in
one atlas (foliage.png: how light or dark each leaf is, and below that its outline). Then the
plants are built from textured cards of those sprays on real trunks and boughs, with normals
that point out of the crown so the light wraps round it. Distant trees are renders of the
near ones. Colours live in the vertices, so seasons can repaint them.

Units: metres, +Y up, standing on y = 0. Vertices: position, normal, uv (origin top left),
sRGB colour, surface kind (as SurfaceKind in Mesh.swift).
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *  # noqa: E402,F403
import numpy as np  # noqa: E402
from mathutils import Matrix  # noqa: E402

OUT = sys.argv[1]
GENERIC, NEEDLES, LEAVES, GRASS = 0, 4, 5, 6
TILE, GRID = 512, 4
MEAN = 0.35          # linear value in the atlas that leaves the vertex colour unchanged

TILES = ["spruce", "pine", "birch", "broad", "bush", "fern", "grass1", "grass2",
         "far_spruce", "far_pine", "far_birch", "far_broad", "twig", "flower_y", "flower_p", "flower_w"]
SOLID = (0.5 / (TILE * GRID), 0.5 / (TILE * GRID))      # one opaque texel block in the corner

norm = lambda v: v / max(np.linalg.norm(v), 1e-9)  # noqa: E731


# ---------------------------------------------------------------- 2D sprays, modelled flat and rendered from above
class Flat:
    """Leaves and stems in the unit square (x right, y up, z towards the camera)."""

    def __init__(self, seed):
        self.P, self.T, self.C, self.rnd = [], [], [], random.Random(seed)

    def leaf(self, at, angle, length, width, color, z=0.0, tip=0.9, fold=0.25, wide=0.4):
        """A pointed leaf folded along its midrib."""
        r = self.rnd
        d = np.array([math.cos(angle), math.sin(angle), 0])
        s = np.array([-d[1], d[0], 0])
        tilt = r.uniform(-0.5, 0.5)
        b = len(self.P)
        prof = [(0, 0), (wide * 0.45, 0.72), (wide, 1.0), (wide + (1 - wide) * 0.45, 0.72 * tip), (1, 0.04)]
        for t, w in prof:
            c = np.array([*at, z]) + d * (t * length) + np.array([0, 0, 0.12 * length * math.sin(t * 3)])
            for k in (-1, 0, 1):
                self.P.append(c + s * (k * w * width / 2) + np.array([0, 0, (abs(k) * fold + k * tilt * 0.4) * w * width]))
                self.C.append(color)
        for i in range(len(prof) - 1):
            for k in range(2):
                a = b + i * 3 + k
                self.T += [[a, a + 3, a + 4], [a, a + 4, a + 1]]

    def stem(self, pts, w0, w1, color, z=0.0):
        b = len(self.P)
        n = len(pts)
        for i, p in enumerate(pts):
            q0, q1 = np.array(pts[max(i - 1, 0)]), np.array(pts[min(i + 1, n - 1)])
            d = norm(q1 - q0)
            s = np.array([-d[1], d[0]])
            w = (w0 + (w1 - w0) * i / (n - 1)) / 2
            for k, h in ((-1, 0), (0, w), (1, 0)):
                self.P.append(np.array([p[0] + s[0] * w * k, p[1] + s[1] * w * k, z + h]))
                self.C.append(color)
        for i in range(n - 1):
            for k in range(2):
                a = b + i * 3 + k
                self.T += [[a, a + 3, a + 4], [a, a + 4, a + 1]]

    base = (1, 1, 1)

    def tint(self, spread=0.18, warm=0.10):
        """Multiplier colour: around 1, each leaf a little different."""
        r = self.rnd
        v, w = 1 + r.uniform(-spread, spread), r.uniform(-warm, warm)
        return (v * (1 + w) * self.base[0], v * self.base[1], v * (1 - w * 1.2) * self.base[2])


BARK = (0.75, 0.55, 0.42)


def spruce_tile():
    """One bough seen from above: base at the left, tip at the right."""
    f = Flat(1)
    r = f.rnd

    def twig(x, y, ang, ln, depth):
        n = 7
        pts = [(x + math.cos(ang) * ln * t / n, y + math.sin(ang) * ln * t / n - 0.02 * ln * (t / n) ** 2) for t in range(n + 1)]
        f.stem(pts, 0.007 if depth else 0.014, 0.003, BARK, z=0.0)
        m = int(ln / 0.0062)
        for i in range(m):
            t = (i + r.random()) / m
            px, py = x + math.cos(ang) * ln * t, y + math.sin(ang) * ln * t
            for s in (-1, 1):
                a = ang + s * r.uniform(0.55, 1.0)
                f.leaf((px, py), a, r.uniform(0.030, 0.042) * (1 - 0.35 * t), 0.0085, f.tint(0.22, 0.06), z=r.uniform(0, 0.02), fold=0.1)
        for s in (-0.25, 0, 0.25):
            f.leaf((x + math.cos(ang) * ln * 0.98, y + math.sin(ang) * ln * 0.98), ang + s, 0.034, 0.009, (1.45, 1.4, 0.95), z=0.02)   # fresh tips
    twig(0.0, 0.5, 0.0, 0.96, 0)
    k = 0
    for i in range(22):
        x = 0.01 + i * 0.043
        ln = 0.56 * (1 - x) ** 0.55 * (0.75 + 0.25 * min(1, x * 5)) + 0.04
        for s in (-1, 1):
            k += 1
            twig(x + 0.02 * (s > 0), 0.5, s * r.uniform(0.95, 1.2), ln * r.uniform(0.88, 1.05), 1)
    return f


def pine_tile():
    """Tufts of long needles at the ends of a few twigs."""
    f = Flat(2)
    r = f.rnd
    ends = [(0.93, 0.5)] + [(x, 0.5 + s * y) for x, y in ((0.80, 0.24), (0.60, 0.33), (0.38, 0.31), (0.68, 0.10), (0.45, 0.13), (0.22, 0.20)) for s in (-1, 1)]
    for (x, y) in ends:
        f.stem([(x - 0.13, 0.5 + (y - 0.5) * 0.75), (x, y)], 0.012, 0.007, BARK)
        for _ in range(190):
            a = r.uniform(-math.pi, math.pi)
            ln = r.uniform(0.09, 0.16)
            f.leaf((x + r.uniform(-0.035, 0.02), y + r.uniform(-0.02, 0.02)), a, ln, 0.0068, f.tint(0.3, 0.08), z=r.uniform(0, 0.08), fold=0.1)
    f.stem([(0.2, 0.5), (0.5, 0.505), (0.93, 0.5)], 0.020, 0.010, BARK)
    return f


def leafy(seed, count, leaf, droop, twigs, spread, color=None, base=(0.5, 0.97)):
    """A spray hanging or standing from `base`; leaves along branching twigs."""
    f = Flat(seed)
    r = f.rnd
    tips = []
    for i in range(twigs):
        a0 = -math.pi / 2 + (i / (twigs - 1) - 0.5) * spread + r.uniform(-0.12, 0.12)
        ln = r.uniform(0.62, 0.92) * (1 - 0.25 * abs(i / (twigs - 1) - 0.5) * 2)
        pts, x, y, a = [], *base, a0
        n = 14
        for _ in range(n + 1):
            pts.append((x, y))
            x += math.cos(a) * ln / n
            y += math.sin(a) * ln / n
            a += (-math.pi / 2 - a) * droop + r.uniform(-0.12, 0.12)
        f.stem(pts, 0.012, 0.004, BARK)
        tips.append(pts)
    for _ in range(count):
        pts = r.choice(tips)
        i = min(len(pts) - 1, int((0.12 + 0.88 * r.random() ** 0.8) * len(pts)))
        x, y = pts[i]
        a = r.uniform(-math.pi, math.pi) if r.random() < 0.35 else -math.pi / 2 + r.uniform(-1.4, 1.4)
        ln = leaf * r.uniform(0.75, 1.2)
        x += r.uniform(-0.055, 0.055)
        y += r.uniform(-0.05, 0.05)
        x, y = min(max(x, ln + 0.01), 0.99 - ln), min(max(y, ln + 0.01), 0.99 - ln * 0.6)
        f.leaf((x, y), a, ln, ln * 0.72, f.tint(0.26, 0.10), z=r.uniform(0, 0.12))
    return f


def fern_tile():
    f = Flat(6)
    r = f.rnd
    for i, a0 in enumerate((0.25, 0.62, 1.0, 1.35, 1.75, 2.1, 2.5, 2.9)):
        x, y, a = 0.5, 0.02, a0 if i % 2 else a0
        ln = r.uniform(0.55, 0.72) if 0.5 < a0 < 2.6 else 0.48
        n = 26
        pts = []
        for k in range(n):
            pts.append((x, y))
            x += math.cos(a) * ln / n * 1.3
            y += math.sin(a) * ln / n * 1.3
            a += (0.035 if a0 > math.pi / 2 else -0.035) * (1 + k / n)
        f.stem(pts, 0.008, 0.002, (0.9, 1.0, 0.6), z=i * 0.01)
        for k in range(3, n - 1):
            d = math.atan2(pts[k + 1][1] - pts[k][1], pts[k + 1][0] - pts[k][0])
            w = 0.105 * math.sin(math.pi * (k / n) ** 0.75) + 0.012
            for s in (-1, 1):
                f.leaf(pts[k], d + s * 1.2, w, 0.026, f.tint(0.12, 0.05), z=i * 0.01, wide=0.25)
    return f


def grass_tile(seed, n, seedheads, base=(1, 1, 1)):
    f = Flat(seed)
    f.base = base
    r = f.rnd
    for i in range(n):
        x = 0.5 + r.gauss(0, 0.17)
        x = min(max(x, 0.08), 0.92)
        h = r.uniform(0.35, 0.92) * (1 - 0.8 * abs(x - 0.5))
        lean = (x - 0.5) * 0.8 + r.uniform(-0.22, 0.22)
        pts = [(min(max(x + lean * h * (t / 6) ** 2, 0.01), 0.99), h * t / 6) for t in range(7)]
        c = f.tint(0.30, 0.16)
        f.stem(pts, r.uniform(0.014, 0.024), 0.002, c, z=r.uniform(0, 0.1))
        if i < seedheads:
            for k in range(14):
                q = 0.72 + 0.28 * k / 14
                p = pts[min(6, int(q * 6))]
                f.leaf((p[0], h * q), math.pi / 2 + (-1) ** k * 0.5, 0.045, 0.013, (1.9, 1.35, 0.9), z=0.12)
    return f


def flower_tile(kind):
    f = grass_tile(20 + kind, 26, 0, (0.10, 0.17, 0.035))
    r = f.rnd
    k = 0.93
    for i in range(7 if kind != 1 else 4):
        x, h = r.uniform(0.18, 0.82), r.uniform(0.55, 0.88)
        f.stem([(0.5 + (x - 0.5) * 0.5, 0.0), (x, h * 0.6), (x, h)], 0.011, 0.007, (0.09, 0.16, 0.03), z=0.11)
        if kind == 1:      # lupin spire
            for j in range(80):
                t = j / 80
                a = r.uniform(-0.6, 0.6) + (0 if r.random() < 0.5 else math.pi)
                w = 0.055 * (1 - t * 0.75)
                f.leaf((x, h * 0.50 + t * h * 0.60 * k), a, w, w * 0.6, (0.22, 0.10, 0.52) if r.random() < 0.8 else (0.45, 0.25, 0.70), z=0.13 + r.uniform(0, 0.03))
        else:
            petals, ln, c = (6, 0.045, (0.85, 0.60, 0.03)) if kind == 0 else (14, 0.060, (0.85, 0.85, 0.80))
            for j in range(petals):
                f.leaf((x, h), 2 * math.pi * j / petals, ln, ln * (0.75 if kind == 0 else 0.34), c, z=0.14, wide=0.6)
            for j in range(9):
                f.leaf((x, h), 2 * math.pi * j / 9, 0.017, 0.013, (0.75, 0.45, 0.03), z=0.16)
    return f


def twig_tile():
    f = Flat(12)
    r = f.rnd

    def grow(x, y, a, ln, w, depth):
        n = 6
        pts = [(x, y)]
        for _ in range(n):
            a += r.uniform(-0.12, 0.12)
            x += math.cos(a) * ln / n
            y += math.sin(a) * ln / n
            pts.append((min(max(x, 0.01), 0.99), min(max(y, 0.01), 0.99)))
        f.stem(pts, w, w * 0.55, (1, 1, 1))
        if depth:
            for k in range(1, n + 1):
                for s in (-1, 1):
                    if r.random() < 0.85:
                        grow(*pts[k], a + s * r.uniform(0.35, 0.75), ln * r.uniform(0.38, 0.58), w * 0.5, depth - 1)
    grow(0.5, 0.01, math.pi / 2, 0.62, 0.020, 3)
    return f


# ---------------------------------------------------------------- rendering tiles
def scene(size, samples):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = 'CYCLES'
    s.cycles.samples = samples
    s.cycles.use_denoising = False
    s.cycles.transparent_max_bounces = 48
    s.cycles.max_bounces = 3
    s.render.film_transparent = True
    s.render.resolution_x = s.render.resolution_y = size
    s.view_settings.view_transform = 'Raw'
    s.render.image_settings.file_format = 'OPEN_EXR'
    s.render.image_settings.color_mode = 'RGBA'
    w = bpy.data.worlds.new("w")
    s.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.75
    c = bpy.data.cameras.new("c")
    c.type = 'ORTHO'
    o = bpy.data.objects.new("c", c)
    s.collection.objects.link(o)
    s.camera = o
    L = bpy.data.lights.new("sun", 'SUN')
    L.energy = 1.6
    L.angle = 0.6
    lo = bpy.data.objects.new("sun", L)
    s.collection.objects.link(lo)
    return s, o, lo


def shoot(s):
    path = os.path.join(OUT, "_tile.exr")
    s.render.filepath = path
    bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(path)
    a = np.empty(len(im.pixels), np.float32)
    im.pixels.foreach_get(a)
    n = s.render.resolution_x
    bpy.data.images.remove(im)
    os.remove(path)
    a = a.reshape(n, n, 4)[::-1]           # row 0 at the top
    rgb = a[..., :3] / np.maximum(a[..., 3:], 1e-4)
    return rgb, a[..., 3]


def material(atlas=None):
    m = bpy.data.materials.new("m")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    dif = nt.nodes.new("ShaderNodeBsdfDiffuse" if atlas is None else "ShaderNodeEmission")
    at = nt.nodes.new("ShaderNodeAttribute")
    at.attribute_name = "c"
    if atlas is None:
        nt.links.new(at.outputs["Color"], dif.inputs["Color"])
        nt.links.new(dif.outputs[0], out.inputs[0])
        return m
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = atlas
    mul = nt.nodes.new("ShaderNodeVectorMath")
    mul.operation = 'MULTIPLY'
    nt.links.new(tex.outputs["Color"], mul.inputs[0])
    nt.links.new(at.outputs["Color"], mul.inputs[1])
    nt.links.new(mul.outputs[0], dif.inputs["Color"])
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    gt = nt.nodes.new("ShaderNodeMath")
    gt.operation = 'GREATER_THAN'
    gt.inputs[1].default_value = 0.4
    nt.links.new(tex.outputs["Alpha"], gt.inputs[0])
    nt.links.new(gt.outputs[0], mix.inputs[0])
    nt.links.new(tr.outputs[0], mix.inputs[1])
    nt.links.new(dif.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs[0])
    return m


def to_object(P, T, C, mat, uv=None, N=None):
    me = bpy.data.meshes.new("m")
    me.from_pydata([tuple(p) for p in P], [], [tuple(t) for t in T])
    a = me.color_attributes.new("c", 'FLOAT_COLOR', 'POINT')
    a.data.foreach_set("color", np.c_[np.asarray(C, np.float32), np.ones(len(P), np.float32)].astype(np.float32).ravel())
    if uv is not None:
        l = me.uv_layers.new(name="uv")
        l.data.foreach_set("uv", np.array([[uv[i][0], 1 - uv[i][1]] for t in T for i in t], np.float32).ravel())
    if N is not None:
        me.polygons.foreach_set("use_smooth", np.ones(len(T), bool))
        me.normals_split_custom_set_from_vertices([tuple(n) for n in N])
    me.materials.append(mat)
    ob = bpy.data.objects.new("m", me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def bleed(rgb, alpha, steps=24):
    """Grows leaf colour into the empty pixels, so filtering never picks up black."""
    rgb, w = rgb * (alpha[..., None] > 0.3), (alpha > 0.3).astype(np.float32)
    acc, ww = rgb.copy(), w.copy()
    mean = rgb[w > 0].mean(axis=0) if (w > 0).any() else np.ones(3) * MEAN
    for _ in range(steps):
        a = sum(np.roll(acc * ww[..., None], s, ax) for s, ax in ((1, 0), (-1, 0), (1, 1), (-1, 1)))
        b = sum(np.roll(ww, s, ax) for s, ax in ((1, 0), (-1, 0), (1, 1), (-1, 1)))
        new = (ww == 0) & (b > 0)
        acc[new] = a[new] / b[new][:, None]
        ww[new] = 1
    acc[ww == 0] = mean
    return acc


def finish(rgb, alpha, target=MEAN, normalise=True):
    solid = alpha > 0.5
    if normalise and solid.any():
        lum = (rgb[solid] @ [0.2126, 0.7152, 0.0722]).mean()
        rgb = rgb * (target / lum)
    return bleed(rgb, alpha), alpha


def render_flat(f):
    s, cam, sun = scene(TILE, 20)
    cam.location = (0.5, 0.5, 3)
    cam.data.ortho_scale = 1.0
    sun.rotation_euler = (math.radians(35), math.radians(-25), 0)
    to_object(f.P, f.T, np.array(f.C) * 0.45, material())
    return shoot(s)


# ---------------------------------------------------------------- 3D plants from cards
class Plant:
    def __init__(self, seed):
        self.P, self.N, self.UV, self.C, self.K, self.T = [], [], [], [], [], []
        self.rnd = random.Random(seed)

    def vert(self, p, n, uv, c, k):
        self.P.append(np.asarray(p, float))
        self.N.append(norm(np.asarray(n, float)))
        self.UV.append(uv)
        self.C.append(c)
        self.K.append(k)
        return len(self.P) - 1

    def quad(self, corners, uvs, normals, colors, kind):
        i = [self.vert(p, n, u, c, kind) for p, n, u, c in zip(corners, normals, uvs, colors)]
        self.T += [[i[0], i[1], i[2]], [i[0], i[2], i[3]]]

    def limb(self, pts, r0, r1, sides, color, kind=GENERIC, rings=None):
        """A tapering trunk or bough through pts, outward faces only."""
        n = len(pts)
        rows = []
        for i, p in enumerate(pts):
            p = np.asarray(p, float)
            d = norm(np.asarray(pts[min(i + 1, n - 1)], float) - np.asarray(pts[max(i - 1, 0)], float))
            a = norm(np.cross(d, [0, 0, 1.0] if abs(d[2]) < 0.9 else [1.0, 0, 0]))
            b = np.cross(d, a)
            r = r0 + (r1 - r0) * i / (n - 1)
            c = rings(i / (n - 1)) if rings else color
            rows.append([self.vert(p + (a * math.cos(t) + b * math.sin(t)) * r, a * math.cos(t) + b * math.sin(t), SOLID, c, kind)
                         for t in (2 * math.pi * k / sides for k in range(sides))])
        for u, v in zip(rows, rows[1:]):
            for k in range(sides):
                j = (k + 1) % sides
                self.T += [[u[k], u[j], v[j]], [u[k], v[j], v[k]]]


def tile_uv(name, u, v, inset=0.01):
    """u right, v up inside the tile -> atlas uv with the origin at the top left."""
    i = TILES.index(name)
    u, v = inset + u * (1 - 2 * inset), inset + v * (1 - 2 * inset)
    return ((i % GRID + u) / GRID, (i // GRID + 1 - v) / GRID)


def shade(c, k):
    return tuple(min(1.0, x * k) for x in c)


def spruce(seed, height, whorls, per, width=1.0, dark=(0.13, 0.235, 0.13)):
    p = Plant(seed)
    r = p.rnd
    p.limb([(0, 0, 0), (0, height * 0.5, 0), (0, height * 0.97, 0)], 0.017 * height, 0.02, 6, (0.31, 0.24, 0.19))
    y0 = height * 0.15
    core = shade(dark, 0.42)
    p.limb([(0, height * 0.12, 0), (0, height * 0.5, 0), (0, height * 0.93, 0)], height * 0.040 * width, 0.02, 5, core, NEEDLES)
    for i in range(whorls):
        f = i / (whorls - 1)
        y = y0 + (height * 0.985 - y0) * f ** 0.92
        L = width * height * 0.185 * ((1 - f) ** 0.85 * (0.82 + 0.18 * min(1, f * 6)) + 0.055)
        n = max(4, round(per * (1 - 0.45 * f)))
        turn = i * 2.4
        for k in range(n):
            a = turn + 2 * math.pi * k / n + r.uniform(-0.22, 0.22)
            ln = L * r.uniform(0.85, 1.12)
            d = np.array([math.cos(a), 0, math.sin(a)])
            s = np.array([-d[2], 0, d[0]])
            rise = 0.10 * f - 0.42 * (1 - f)
            base = np.array([0, y + r.uniform(-0.5, 0.5) * height / whorls * 0.7, 0])
            tip = base + d * ln + np.array([0, rise * ln, 0])
            half = ln * 0.50 + 0.16
            drop = half * (1.05 - 0.25 * f)
            up = np.array([0, 1.0, 0])
            ci, co = shade(dark, 0.62 + 0.25 * f), shade(dark, 1.10 + 0.25 * f)
            nb, nt = d * 0.75 + up * 0.55, d * 0.9 + up * 0.55
            i0 = p.vert(base, nb, tile_uv("spruce", 0, 0.5), ci, NEEDLES)
            i1 = p.vert(tip, nt, tile_uv("spruce", 1, 0.5), co, NEEDLES)
            for sgn in (-1, 1):          # two wings folded down from the bough, like hanging twigs
                v = 0.5 + 0.5 * sgn
                i2 = p.vert(tip + s * sgn * half * 0.80 - up * drop, nt + s * sgn * 0.7, tile_uv("spruce", 1, v), shade(co, 0.92), NEEDLES)
                i3 = p.vert(base + s * sgn * half * 0.75 - up * drop * 0.75, nb + s * sgn * 0.7, tile_uv("spruce", 0, v), shade(ci, 0.9), NEEDLES)
                p.T += [[i0, i1, i2], [i0, i2, i3]]
    # leader
    for a in (0.3, 1.9):
        d = np.array([math.cos(a), 0, math.sin(a)]) * height * 0.028
        b, t = np.array([0, height * 0.90, 0]), np.array([0, height * 1.01, 0])
        c = shade(dark, 1.2)
        p.quad([b - d, b + d, t + d * 0.7, t - d * 0.7], [tile_uv("spruce", 0.35, 0.15), tile_uv("spruce", 0.35, 0.85), tile_uv("spruce", 1, 0.85), tile_uv("spruce", 1, 0.15)],
               [d + [0, 0.5, 0]] * 4, [c] * 4, NEEDLES)
    return p


def clumps(p, tile, kind, color, centre, radii, count, size, hang, shell=0.55, flat=0.0, cross=2):
    """Fills an ellipsoid with sprays; light outside and on top, dark inside and below."""
    r = p.rnd
    centre, radii = np.asarray(centre, float), np.asarray(radii, float)
    ga = math.pi * (3 - math.sqrt(5))
    for i in range(count):
        z = 1 - 2 * (i + 0.5) / count
        a = i * ga + r.uniform(-0.3, 0.3)
        q = math.sqrt(1 - z * z)
        u = np.array([math.cos(a) * q, z, math.sin(a) * q])
        rad = shell + (1 - shell) * r.random() ** 0.5
        at = centre + u * radii * rad
        n = norm(u / radii * radii.mean() + np.array([0, 0.25, 0]))
        sz = size * r.uniform(0.8, 1.2)
        for j in range(cross):
            # the card faces roughly outwards, its top towards the sky (or along the bough for hanging sprays)
            b = r.uniform(-0.5, 0.5) + j * math.pi / cross
            face = norm(np.array([math.cos(a + b), r.uniform(-0.25, 0.45) + 0.5 * z * (1 - hang), math.sin(a + b)]))
            right = norm(np.cross([0, 1.0, 0], face))
            up = np.cross(face, right)
            tilt = r.uniform(-0.45, 0.45) * (1 - hang * 0.6)
            right, up = right * math.cos(tilt) + up * math.sin(tilt), up * math.cos(tilt) - right * math.sin(tilt)
            c0 = at - up * sz * 0.5 * hang
            flip = 1 if r.random() < 0.5 else -1
            pts = [c0 + right * sx * sz / 2 * flip + up * sy * sz / 2 for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            uvs = [tile_uv(tile, *t) for t in ((0, 0), (1, 0), (1, 1), (0, 1))]
            cols, nors = [], []
            for q_ in pts:
                e = (q_ - centre) / radii
                d = min(1.25, np.linalg.norm(e))
                k = (0.50 + 0.50 * min(1, d) ** 1.6) * (0.80 + 0.24 * max(-1, min(1, e[1])))
                cols.append(shade(color, k * 1.12))
                nors.append(norm(e / radii * radii.mean() * 0.8 + n * 0.5 + np.array([0, 0.2, 0])))
            p.quad(pts if flip > 0 else pts, uvs, nors, cols, kind)


BIRCH_BARK = (0.86, 0.85, 0.81)


def birch(seed, height, n, size, cross=2, sides=6):
    p = Plant(seed)
    r = p.rnd
    lean = np.array([r.uniform(-0.03, 0.03), 0, r.uniform(-0.03, 0.03)]) * height
    pts = [np.array([0, height * t, 0]) + lean * math.sin(t * 2.6) for t in np.linspace(0, 0.9, 10 if sides > 3 else 4)]
    marks = [1, 0.95, 0.42, 1, 0.98, 0.5, 1, 0.9, 0.55, 0.4]

    def ring(t):
        k = marks[min(9, int(t * 9.99))] if sides > 3 else 0.92
        return shade(BIRCH_BARK, 0.45 if t == 0 else k)
    p.limb(pts, 0.0135 * height, 0.02, sides, BIRCH_BARK, rings=ring)
    if sides > 3:
        for i in range(7):
            t = 0.34 + i * 0.075
            a = i * 2.4
            b = np.array([0, height * t, 0]) + lean * math.sin(t * 2.6)
            e = b + np.array([math.cos(a) * 0.13, 0.13, math.sin(a) * 0.13]) * height
            p.limb([b, (b + e) / 2 + [0, 0.02 * height, 0], e], 0.05, 0.015, 3, (0.42, 0.36, 0.32))
    green = (0.375, 0.485, 0.205)
    clumps(p, "birch", LEAVES, green, lean * 0.8 + [0, height * 0.64, 0], (height * 0.185, height * 0.34, height * 0.185), n, size, 0.85, cross=cross)
    return p


def broadleaf(seed, height, lobes, n, size, cross=2, sides=7, green=(0.27, 0.385, 0.165)):
    p = Plant(seed)
    r = p.rnd
    fork = height * 0.30
    p.limb([(0, 0, 0), (0.05, fork * 0.5, 0), (0, fork, 0.05), (0, height * 0.6, 0)], 0.030 * height, 0.06, sides, (0.36, 0.30, 0.24),
           rings=lambda t: shade((0.36, 0.30, 0.24), 0.65 + 0.35 * min(1, t * 4)))
    cs = [((0, height * 0.70, 0), (height * 0.27, height * 0.27, height * 0.27), 1.0)]
    for i in range(lobes):
        a = i * 2 * math.pi / lobes + r.uniform(-0.3, 0.3)
        R = height * r.uniform(0.17, 0.22)
        c = (math.cos(a) * height * 0.21, height * r.uniform(0.46, 0.64), math.sin(a) * height * 0.21)
        cs.append((c, (R, R * 0.85, R), 0.55))
        if sides > 3:
            p.limb([(0, fork, 0), (c[0] * 0.5, (fork + c[1]) / 2 + 0.1, c[2] * 0.5), c], 0.013 * height, 0.03, 4, (0.34, 0.28, 0.23))
    tot = sum(w for _, _, w in cs)
    for c, R, w in cs:
        clumps(p, "broad", LEAVES, green, c, R, max(4, round(n * w / tot)), size, 0.25, cross=cross)
    return p


def pine(seed, height, n, size, cross=2, sides=6):
    p = Plant(seed)
    r = p.rnd
    bark = lambda t: (0.37 + 0.18 * min(1, t * 1.6), 0.30 + 0.07 * min(1, t * 1.6), 0.25 + 0.01 * t)  # noqa: E731
    bend = height * 0.02
    p.limb([(math.sin(t * 5) * bend, height * t, math.cos(t * 4) * bend - bend) for t in np.linspace(0, 0.9, 7 if sides > 3 else 3)],
           0.017 * height, 0.05, sides, (0.5, 0.35, 0.24), rings=bark)
    green = (0.205, 0.315, 0.175)
    tiers = [(0.91, 0.14, 0.02, 0.085), (0.80, 0.14, 0.12, 0.065), (0.77, 0.14, 0.13, 0.065), (0.72, 0.13, 0.15, 0.055), (0.62, 0.10, 0.15, 0.045)]
    for i, (h, R, off, rh) in enumerate(tiers):
        a = i * 2.2 + seed
        c = np.array([math.cos(a) * off, h, math.sin(a) * off]) * height
        if off > 0 and sides > 3:
            p.limb([(0, (h - 0.06) * height, 0), tuple(c * [0.6, 1, 0.6] - [0, 0.02 * height, 0]), tuple(c)], 0.07, 0.02, 3, bark(0.8))
        clumps(p, "pine", NEEDLES, green, c, (R * height, rh * height, R * height), max(3, n // len(tiers)), size, 0.0, shell=0.35, cross=cross)
    return p


def bush(seed, height, n, size, green, wide=1.15):
    p = Plant(seed)
    clumps(p, "bush", LEAVES, green, (0, height * 0.42, 0), (height * 0.55 * wide, height * 0.50, height * 0.55 * wide), n, size, 0.1, shell=0.45)
    lo = min(q[1] for q in p.P)
    for q in p.P:
        q[1] = max(q[1], lo * 0.3)
    return p


def fan(seed, tile, kind, color, cards, w, h, lean=0.18, up=0.75, count=1, spread=0.0, ground=0.55):
    """Crossed upright cards: grass, ferns and flowers. Normals mostly up, so they match the ground's light."""
    p = Plant(seed)
    r = p.rnd
    for c in range(count):
        o = np.array([r.uniform(-spread, spread), 0, r.uniform(-spread, spread)])
        for j in range(cards):
            a = math.pi * j / cards + r.uniform(-0.25, 0.25) + c
            d, f = np.array([math.cos(a), 0, math.sin(a)]), np.array([-math.sin(a), 0, math.cos(a)])
            s = r.uniform(0.85, 1.15)
            le = f * lean * h * r.uniform(-1, 1)
            base = o + f * r.uniform(-0.12, 0.12) * w
            pts = [base - d * w * s / 2, base + d * w * s / 2, base + d * w * s / 2 + le + [0, h * s, 0], base - d * w * s / 2 + le + [0, h * s, 0]]
            n = [f * 0.2 + np.array([0, up, 0]) - d * 0.15, f * 0.2 + np.array([0, up, 0]) + d * 0.15] * 2
            uv = [tile_uv(tile, *t) for t in ((0, 0), (1, 0), (1, 1), (0, 1))]
            p.quad(pts, uv, n, [shade(color, ground)] * 2 + [color] * 2, kind)
    return p


def juniper(seed, height):
    p = Plant(seed)
    r = p.rnd
    c = (0.20, 0.295, 0.205)
    for i in range(16):
        a, f = i * 2.4, (i % 8) / 8
        d = np.array([math.cos(a), 0, math.sin(a)])
        s = np.array([-d[2], 0, d[0]])
        base = np.array([0, height * f * 0.62, 0]) + d * 0.04
        tip = base + d * height * 0.20 * (1 - f * 0.6) + np.array([0, height * 0.42, 0])
        w = s * height * 0.16
        k = 0.75 + 0.35 * f
        p.quad([base - w * 0.7, base + w * 0.7, tip + w * 0.12, tip - w * 0.12], [tile_uv("spruce", *t) for t in ((0, 0.12), (0, 0.88), (1, 0.88), (1, 0.12))],
               [d - s * 0.4 + [0, 0.3, 0], d + s * 0.4 + [0, 0.3, 0]] * 2, [shade(c, k * 0.55)] * 2 + [shade(c, k * 1.1)] * 2, NEEDLES)
    return p


def rock(seed, flat, sub=2):
    """A weathered boulder, smooth-shaded, with moss on top."""
    p = Plant(seed)
    r = p.rnd
    b = bmesh.new()
    bmesh.ops.create_icosphere(b, subdivisions=sub, radius=1)
    planes = [(norm(np.array([r.gauss(0, 1), r.gauss(0.2, 0.8), r.gauss(0, 1)])), r.uniform(0.62, 0.88)) for _ in range(9)]
    off = [r.uniform(0, 50) for _ in range(3)]
    from mathutils import noise
    for v in b.verts:
        q = np.array(v.co[:])
        q = np.array([q[0], q[2], -q[1]])
        for n, d in planes:            # flattened facets, as if split by frost
            e = q.dot(n) - d
            if e > 0:
                q = q - n * e * 0.85
        q = q * (1 + 0.10 * noise.noise(Vector(q * 2.1 + off)))
        v.co = Vector((q[0] * 1.05, q[1] * flat, q[2] * 0.9))
    bmesh.ops.triangulate(b, faces=b.faces)
    lo = min(v.co.y for v in b.verts)
    ht = max(v.co.y for v in b.verts) - lo
    vs, p.T = corners(b, lambda f: 0, 28)
    for co, nn, _, _ in vs:
        n = np.array(nn[:])
        h = (co.y - lo) / ht
        g = 0.43 + 0.13 * noise.noise(co * 3 + Vector(off)) + 0.06 * noise.noise(co * 9)
        c = np.array([g * 1.03, g, g * 0.94]) * (0.55 + 0.45 * min(1, h * 2.2))
        moss = max(0, min(1, (n[1] - 0.5) * 2.5 + noise.noise(co * 2.5 + Vector(off)) * 1.6))
        c = c * (1 - moss * 0.8) + np.array([0.27, 0.33, 0.15]) * moss * 0.8
        p.vert(np.array([co.x, h, co.z]) * [0.75, 1, 0.75], n, SOLID, tuple(c), GENERIC)
    b.free()
    return p


def far(name, kind, color, w, y0, y1, trunk=None, cards=2):
    """Distant tree: crossed renders of the near one."""
    p = Plant(1)
    if trunk:
        p.limb([(0, 0, 0), (0, trunk[0], 0)], trunk[1], trunk[1] * 0.5, 3, trunk[2])
    for j in range(cards):
        a = math.pi * j / cards + 0.3
        d, f = np.array([math.cos(a), 0, math.sin(a)]), np.array([-math.sin(a), 0, math.cos(a)])
        for s in (-1, 1):       # two halves, so the light can wrap round
            pts = [np.array([0, y0, 0]), d * s * w / 2 + [0, y0, 0], d * s * w / 2 + [0, y1, 0], np.array([0, y1, 0])]
            uv = [tile_uv(name, *t) for t in ((0.5, 0), (0.5 + s * 0.5, 0), (0.5 + s * 0.5, 1), (0.5, 1))]
            lo, hi = np.array([0, 0.15, 0]), np.array([0, 0.75, 0])
            p.quad(pts, uv, [f * 0.4 + lo, d * s + lo, d * s + hi, f * 0.4 + hi], [shade(color, 0.80)] * 2 + [shade(color, 1.05)] * 2, kind)
    return p


def bare(seed, height, trunk_color, w, y0, cards=3, tilt=0.0):
    p = Plant(seed)
    p.limb([(0, 0, 0), (0, height * 0.5, 0), (0, height * 0.85, 0)], 0.014 * height, 0.03, 5, trunk_color, rings=lambda t: shade(trunk_color, 0.6 if t == 0 else 1))
    for j in range(cards):
        a = math.pi * j / cards
        d, f = np.array([math.cos(a), 0, math.sin(a)]), np.array([-math.sin(a), 0, math.cos(a)])
        pts = [d * -w / 2 + [0, y0, 0], d * w / 2 + [0, y0, 0], d * w / 2 + [0, height, 0], d * -w / 2 + [0, height, 0]]
        p.quad(pts, [tile_uv("twig", *t) for t in ((0, 0), (1, 0), (1, 1), (0, 1))], [f * 0.8 - d * 0.4 + [0, 0.3, 0], f * 0.8 + d * 0.4 + [0, 0.3, 0]] * 2,
               [(0.30, 0.24, 0.22)] * 4, GENERIC)
    return p


# ---------------------------------------------------------------- build
def lin(c):
    return np.asarray(c, float) ** 2.2


def main():
    os.makedirs(OUT, exist_ok=True)
    n = TILE * GRID
    atlas = np.zeros((n, n, 4), np.float32)
    atlas[..., :3] = MEAN

    def put(name, rgb, alpha):
        i = TILES.index(name)
        y, x = i // GRID * TILE, i % GRID * TILE
        atlas[y:y + TILE, x:x + TILE, :3] = rgb
        atlas[y:y + TILE, x:x + TILE, 3] = alpha

    green = {"spruce": spruce_tile(), "pine": pine_tile(), "birch": leafy(3, 520, 0.058, 0.16, 9, 1.9),
             "broad": leafy(4, 430, 0.085, 0.02, 9, 2.9, base=(0.5, 0.80)), "bush": leafy(5, 420, 0.070, 0.0, 9, 3.3, base=(0.5, 0.72)),
             "fern": fern_tile(), "grass1": grass_tile(7, 120, 0), "grass2": grass_tile(8, 90, 16), "twig": twig_tile()}
    for name, f in green.items():
        rgb, a = render_flat(f)
        put(name, *finish(rgb, a))
        print(name, "cover", round(float((a > 0.5).mean()), 2), flush=True)
    for k, name in enumerate(("flower_y", "flower_p", "flower_w")):
        rgb, a = render_flat(flower_tile(k))
        put(name, *finish(rgb / 0.45 * MEAN * 0.9, a, normalise=False))

    def image():
        im = bpy.data.images.new("atlas", n, n, alpha=True, float_buffer=True, is_data=True)
        im.pixels.foreach_set(atlas[::-1].astype(np.float32).ravel())
        im.alpha_mode = 'CHANNEL_PACKED'
        return im

    # near trees, then their portraits for the distance
    H = {"spruce": 17, "pine": 15, "birch": 12, "broad": 11}
    near = {"spruce": spruce(1, 17, 23, 9), "pine": pine(1, 15, 60, 2.6), "birch": birch(1, 12, 62, 1.9), "broad": broadleaf(1, 11, 5, 76, 2.1)}
    kind_of = {"spruce": NEEDLES, "pine": NEEDLES, "birch": LEAVES, "broad": LEAVES}
    cols = {"spruce": (0.13, 0.235, 0.13), "pine": (0.205, 0.315, 0.175), "birch": (0.375, 0.485, 0.205), "broad": (0.27, 0.385, 0.165)}
    box = {}
    for name, p in near.items():
        s, cam, sun = scene(TILE, 16)
        P = np.array(p.P)
        leaf = np.array(p.K) == kind_of[name]
        y0, y1 = P[leaf][:, 1].min(), P[leaf][:, 1].max()
        w = 2 * np.abs(P[leaf][:, [0, 2]]).max()
        box[name] = (w, y0, y1)
        cam.location = (0, (y0 + y1) / 2, 60)
        cam.data.ortho_scale = y1 - y0
        cam.data.clip_end = 200
        sun.rotation_euler = (math.radians(-55), math.radians(-20), 0)
        # squeeze sideways into the square tile
        T = [t for t in p.T if leaf[t[0]]]
        Q = P * [(y1 - y0) / w, 1, 1]
        C = lin(p.C) / lin(cols[name]) * (0.55 + 0.45 * np.clip(np.array(p.N) @ norm(np.array([-0.35, 0.75, 0.55])), 0, 1))[:, None]
        to_object(Q, T, C, material(atlas=image()), uv=p.UV, N=p.N)
        rgb, a = shoot(s)
        rgb = rgb.mean(axis=2, keepdims=True) * 0.6 + rgb * 0.4
        put("far_" + name, *finish(rgb, np.clip(a * 1.15, 0, 1)))
        print("far", name, "cover", round(float((a > 0.5).mean()), 2), np.round(box[name], 2), flush=True)
    atlas[:8, :8] = [MEAN, MEAN, MEAN, 1]

    im = bpy.data.images.new("out", n, 2 * n, alpha=False)
    both = np.clip(np.concatenate([atlas[..., :3], np.repeat(atlas[..., 3:], 3, axis=2)]), 0, 1)     # colour above, outline below
    srgb = np.where(both <= 0.0031308, both * 12.92, 1.055 * both ** (1 / 2.4) - 0.055)
    im.pixels.foreach_set(np.concatenate([srgb, np.ones((2 * n, n, 1))], axis=2)[::-1].astype(np.float32).ravel())
    im.filepath_raw = os.path.join(OUT, "foliage.png")
    im.file_format = 'PNG'
    im.save()

    def far_of(name, trunk):
        w, y0, y1 = box[name]
        return far("far_" + name, kind_of[name], cols[name], w, y0, y1, trunk)

    bushy = [(0.24, 0.36, 0.16), (0.30, 0.40, 0.18), (0.20, 0.32, 0.17)]
    protos = {
        "spruce_0a": near["spruce"], "spruce_0b": spruce(2, 17, 21, 10, 1.18), "spruce_0c": spruce(3, 17, 24, 8, 0.82),
        "spruce_1a": spruce(4, 17, 13, 7, 1.05), "spruce_1b": spruce(5, 17, 13, 7, 0.88),
        "spruce_2": far_of("spruce", None),
        "pine_0a": near["pine"], "pine_0b": pine(2, 15, 55, 2.7), "pine_1": pine(3, 15, 20, 4.0, sides=4),
        "pine_2": far_of("pine", (15 * 0.7, 0.25, (0.53, 0.37, 0.27))),
        "birch_0a": near["birch"], "birch_0b": birch(2, 12, 58, 1.95), "birch_1": birch(3, 12, 22, 3.0, sides=4),
        "birch_2": far_of("birch", (12 * 0.6, 0.16, BIRCH_BARK)),
        "broad_0a": near["broad"], "broad_0b": broadleaf(2, 11, 4, 70, 2.2), "broad_1": broadleaf(3, 11, 3, 24, 3.3, sides=4),
        "broad_2": far_of("broad", (11 * 0.5, 0.25, (0.34, 0.28, 0.23))),
        "bush_a": bush(1, 1.5, 13, 0.95, bushy[0]), "bush_b": bush(2, 1.2, 11, 0.85, bushy[1], 1.4), "bush_c": bush(3, 1.8, 14, 1.0, bushy[2], 0.9),
        "juniper": juniper(1, 2.4),
        "fern": fan(1, "fern", GRASS, (0.30, 0.42, 0.17), 3, 1.15, 0.75, lean=0.5),
        "grass_a": fan(2, "grass1", GRASS, (0.36, 0.45, 0.20), 3, 0.62, 0.42), "grass_b": fan(3, "grass2", GRASS, (0.42, 0.47, 0.23), 3, 0.62, 0.62),
        "grass_c": fan(4, "grass1", GRASS, (0.33, 0.43, 0.19), 2, 0.75, 0.30, count=2, spread=0.3),
        "flower_y": fan(5, "flower_y", GRASS, (1, 1, 1), 2, 0.6, 0.45, ground=0.8), "flower_p": fan(6, "flower_p", GRASS, (1, 1, 1), 2, 0.7, 0.85, ground=0.8),
        "flower_w": fan(7, "flower_w", GRASS, (1, 1, 1), 2, 0.6, 0.55, ground=0.8),
        "rock_a": rock(1, 0.8), "rock_b": rock(2, 0.65), "rock_c": rock(5, 0.9), "rock_d": rock(9, 0.55),
        "bare_birch_0": bare(1, 12, BIRCH_BARK, 5.0, 2.6, 4), "bare_birch_1": bare(1, 12, BIRCH_BARK, 5.0, 2.6, 2),
        "bare_broad_0": bare(2, 11, (0.34, 0.28, 0.23), 7.5, 1.8, 4), "bare_broad_1": bare(2, 11, (0.34, 0.28, 0.23), 7.5, 1.8, 2),
        "bare_bush": bare(3, 1.5, (0.32, 0.26, 0.22), 1.7, 0.0, 3),
    }
    with open(os.path.join(OUT, "nature.bin"), "wb") as fh:
        fh.write(b"PNAT" + struct.pack("<II", 1, len(protos)))
        for name, p in protos.items():
            b = name.encode()
            fh.write(struct.pack("<H", len(b)) + b + struct.pack("<II", len(p.P), len(p.T)))
            for q, m, uv, c, k in zip(p.P, p.N, p.UV, p.C, p.K):
                fh.write(struct.pack("<8f4B", *q, *m, *uv, *[max(0, min(255, round(x * 255))) for x in c], k))
            for t in p.T:
                fh.write(struct.pack("<3H", *t))
            print(f"{name:14s} {len(p.P):5d} verts {len(p.T):5d} tris")


main()
