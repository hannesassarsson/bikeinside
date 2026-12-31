"""Builds Pedly's rider and writes BikeinsideCore/Sources/BikeinsideCore/Resources/rider.bin.

    python build_rider.py <makehuman/data> [output.bin]

The body is a real anatomical human: MakeHuman's CC0 base mesh, shape targets, skeleton
and weights (see human.py), posed on Pedly's bike (pose.py). The cycling kit is cut from
a second surface just outside the skin, and helmet, glasses, shoes and pedals are modelled
here to fit the head and feet. Needs Blender's Python module (pip install bpy).

Coordinates are the app's bike frame: +X forward, +Y up, +Z right, metres, 180 cm rider.
Each face carries a region (jersey, shorts, skin, helmet ...) that the app colours.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
from common import *  # noqa: E402,F403
import numpy as np  # noqa: E402
from mathutils import Matrix  # noqa: E402

import human  # noqa: E402
import pose  # noqa: E402

DATA = sys.argv[1]
OUT = sys.argv[2] if len(sys.argv) > 2 else "rider.bin"

JERSEY, SHORTS, SKIN, HAIR, HELMET, LENS, STRAP, SOCK, SHOE, GLOVE, SLEEVE, VENT, FRAME, HEM, SOLE, GRIPPER, LIP, LOGO = range(18)
BONES = ["torso", "head", "thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R", "foot.R",
         "upperarm.L", "forearm.L", "hand.L", "upperarm.R", "forearm.R", "hand.R"]

H = human.Human(DATA, human.MALE, 1.80)
POSED = pose.seat(H)
J = H.joints
HIP = np.array([*pose.HIP])
SHOULDER = (J["L"]["shoulder"] + J["R"]["shoulder"]) / 2
NECK = J["neck"]


# ---------------------------------------------------------------- MakeHuman's 163 bones -> the app's 14
def share(name):
    side = name[-1] if name[-2:] in (".L", ".R") else None
    base = name[:-2] if side else name
    if side:
        for key, to in (("upperleg", "thigh"), ("lowerleg", "shin"), ("foot", "foot"), ("toe", "foot"), ("upperarm", "upperarm"),
                        ("lowerarm", "forearm"), ("wrist", "hand"), ("metacarpal", "hand"), ("finger", "hand")):
            if base.startswith(key):
                return {f"{to}.{side}": 1.0}
    chain, b = [], name
    while b:
        chain.append(b)
        b = H.bones[b]["parent"]
    if "head" in chain or "neck03" in chain:
        return {"head": 1.0}
    if name == "neck02":
        return {"head": 0.6, "torso": 0.4}
    if name == "neck01":
        return {"head": 0.2, "torso": 0.8}
    return {"torso": 1.0}


M = np.zeros((len(H.names), len(BONES)))
for _i, _n in enumerate(H.names):
    for _b, _w in share(_n).items():
        M[_i, BONES.index(_b)] = _w
W14 = H.W @ M


# ---------------------------------------------------------------- triangle surfaces with attributes
class Surface:
    """Vertices carry position, normal, rest position and weights; everything interpolates when cut."""

    def __init__(self, quads):
        used = sorted({i for f in quads for i in f})
        new = {o: k for k, o in enumerate(used)}
        self.quads = [[new[i] for i in f] for f in quads]
        self.T = np.array([t for f in self.quads for t in ([f[0], f[1], f[2]], [f[0], f[2], f[3]])[:len(f) - 2]])
        self.P, self.R, self.W = POSED[used].copy(), H.rest[used].copy(), W14[used].copy()
        self.FW = H.W[used].copy()
        self.normals()

    def normals(self):
        P, T = self.P, self.T
        n = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]])
        self.N = np.zeros_like(P)
        for k in range(3):
            np.add.at(self.N, T[:, k], n)
        self.N /= np.maximum(np.linalg.norm(self.N, axis=1, keepdims=True), 1e-12)

    def subdivide(self):
        """One Catmull-Clark step (positions smoothed, the rest averaged)."""
        A = [self.P, self.R, self.W, self.FW]
        nv = len(self.P)
        edges, ef = {}, {}
        for fi, f in enumerate(self.quads):
            for a, b in zip(f, f[1:] + f[:1]):
                k = (min(a, b), max(a, b))
                edges.setdefault(k, len(edges))
                ef.setdefault(k, []).append(fi)
        E = np.array(list(edges))
        F = [np.stack([a[f].mean(axis=0) for f in self.quads]) for a in A]
        Em = [(a[E[:, 0]] + a[E[:, 1]]) / 2 for a in A]
        interior = np.array([len(ef[tuple(k)]) == 2 for k in E])
        fp = np.stack([F[0][ef[tuple(k)]].mean(axis=0) for k in E])
        Ep = Em[0].copy()
        Ep[interior] = (Em[0][interior] + fp[interior]) / 2
        n = np.zeros(nv)
        fs, es = np.zeros((nv, 3)), np.zeros((nv, 3))
        val = np.zeros(nv)
        for fi, f in enumerate(self.quads):
            for v in f:
                fs[v] += F[0][fi]
                n[v] += 1
        bs, bc = np.zeros((nv, 3)), np.zeros(nv)
        for k, (a, b) in enumerate(E):
            for v in (a, b):
                es[v] += Em[0][k]
                val[v] += 1
                if not interior[k]:
                    bs[v] += Em[0][k]
                    bc[v] += 1
        n1 = np.maximum(n, 1)[:, None]
        Vp = (fs / n1 + 2 * es / np.maximum(val, 1)[:, None] + (n1 - 3) * self.P) / n1
        edge = bc > 0
        Vp[edge] = self.P[edge] * 0.5 + bs[edge] / np.maximum(bc[edge], 1)[:, None] * 0.5
        q = []
        for fi, f in enumerate(self.quads):
            m = len(f)
            for i in range(m):
                a, b, c = f[i - 1], f[i], f[(i + 1) % m]
                q.append([b, nv + edges[(min(b, c), max(b, c))], nv + len(E) + fi, nv + edges[(min(a, b), max(a, b))]])
        self.P = np.concatenate([Vp, Ep, F[0]])
        self.R, self.W, self.FW = (np.concatenate([a, e, f]) for a, e, f in list(zip(A, Em, F))[1:])
        self.quads = q
        self.T = np.array([t for f in q for t in ([f[0], f[1], f[2]], [f[0], f[2], f[3]])])
        self.normals()
        return self

    def decimate(self, ratio):
        """Fewer triangles where the surface is flat; attributes come from the nearest original point."""
        me = bpy.data.meshes.new("s")
        me.from_pydata(self.P.tolist(), [], self.T.tolist())
        ob = bpy.data.objects.new("s", me)
        bpy.context.scene.collection.objects.link(ob)
        m = ob.modifiers.new("d", 'DECIMATE')
        m.ratio = ratio
        out = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        out.calc_loop_triangles()
        P = np.array([v.co[:] for v in out.vertices])
        T = np.array([t.vertices[:] for t in out.loop_triangles])
        tree = BVHTree.FromPolygons(self.P.tolist(), self.T.tolist())
        idx, wts = np.zeros((len(P), 3), int), np.zeros((len(P), 3))
        for i, p in enumerate(P):
            loc, _, fi, _ = tree.find_nearest(Vector(p))
            t = self.T[fi]
            A, B, C = self.P[t]
            q = np.linalg.lstsq(np.stack([B - A, C - A], axis=1), np.array(loc) - A, rcond=None)[0]
            w = np.clip([1 - q.sum(), q[0], q[1]], 0, 1)
            idx[i], wts[i] = t, w / w.sum()
        for name in ("N", "R", "W", "FW"):
            setattr(self, name, np.einsum("ij,ijk->ik", wts, getattr(self, name)[idx]))
        self.N /= np.maximum(np.linalg.norm(self.N, axis=1, keepdims=True), 1e-12)
        self.P, self.T = P, T
        bpy.data.objects.remove(ob)
        return self

    def cut(self, value, where=None):
        """Splits triangles along value == 0 (value per vertex), so regions get crisp edges."""
        d = np.where(np.abs(value) < 1e-6, 1e-6, value)
        mask = np.ones(len(self.T), bool) if where is None else where
        s = d[self.T] > 0
        cross = mask & (s.any(axis=1) & ~s.all(axis=1))
        made, extra = {}, []

        def mid(a, b):
            k = (min(a, b), max(a, b))
            if k not in made:
                made[k] = len(self.P) + len(extra)
                extra.append((k[0], k[1], d[k[0]] / (d[k[0]] - d[k[1]])))
            return made[k]
        out = [self.T[~cross]]
        new = []
        for t in self.T[cross]:
            u = [int(x) for x in t]
            pos = [d[x] > 0 for x in u]
            i = next(k for k in range(3) if pos[k] != pos[(k + 1) % 3] and pos[k] != pos[(k + 2) % 3])
            a, b, c = u[i], u[(i + 1) % 3], u[(i + 2) % 3]
            ab, ac = mid(a, b), mid(a, c)
            new += [[a, ab, ac], [ab, b, c], [ab, c, ac]]
        if extra:
            i, j, t = (np.array([e[k] for e in extra]) for k in range(3))
            t = t[:, None]
            for name in ("P", "N", "R", "W", "FW"):
                a = getattr(self, name)
                setattr(self, name, np.concatenate([a, a[i] * (1 - t) + a[j] * t]))
            self.T = np.concatenate(out + [np.array(new)])
            self.N /= np.maximum(np.linalg.norm(self.N, axis=1, keepdims=True), 1e-12)
        return self

    def centre(self, a):
        return a[self.T].mean(axis=1)

    def keep(self, faces, *per_face):
        self.T = self.T[faces]
        used = np.unique(self.T)
        new = np.full(len(self.P), -1)
        new[used] = np.arange(len(used))
        self.T = new[self.T]
        for name in ("P", "N", "R", "W", "FW"):
            setattr(self, name, getattr(self, name)[used])
        return [f[faces] for f in per_face]


def along(R, a, b):
    """Parameter along the rest-pose bone a -> b."""
    d = b - a
    return (R - a) @ d / d.dot(d)


def bone_t(R, W, kind):
    """(parameter along the limb, weight of the whole limb) taking the better side."""
    a, b = {"thigh": ("upperleg01", "lowerleg01"), "shin": ("lowerleg01", "foot"), "upperarm": ("upperarm01", "lowerarm01"),
            "forearm": ("lowerarm01", "wrist")}[kind]
    right = R[:, 2] > 0
    tl, tr = (along(R, H.head[f"{a}.{s}"], H.head[f"{b}.{s}"]) for s in "LR")
    return np.where(right, tr, tl)


# limits along the limbs, in the rest pose
SHORTS_END, GRIP = 0.80, 0.73
SOCK_TOP = 0.60
SLEEVE_END, SLEEVE_HEM = 0.74, 0.68
LIMB = {"arm": [BONES.index(b) for b in BONES if "arm" in b or "hand" in b], "leg": [BONES.index(b) for b in BONES if b[:2] in ("th", "sh", "fo")]}
ARM_X = abs(H.head["upperarm01.R"][2])
T_SPINE = SHOULDER - HIP
L_SPINE = np.linalg.norm(T_SPINE)
T_SPINE = T_SPINE / L_SPINE
BACK = np.cross([0, 0, 1.0], T_SPINE)
NECK_DIR = human._norm(J["headpivot"] - NECK)
NECK_CUT = NECK + NECK_DIR * 0.012

pieces = []   # (P, N, regions per face, W, T)


def kind_of(S):
    """0 trunk/head, 1 arm, 2 leg per vertex (rest pose geometry: robust near the joints)."""
    arm = S.W[:, LIMB["arm"]].sum(axis=1) > 0.5
    leg = S.W[:, LIMB["leg"]].sum(axis=1) > 0.5
    return np.where(arm, 1, np.where(leg, 2, 0))


# ---------------------------------------------------------------- the kit: jersey, bib shorts
cloth = Surface(H.groups["helper-tights"]).subdivide().decimate(0.45)
# the kit follows the body closely but bridges the small hollows
cloth.P = cloth.P + cloth.N * 0.0012


def cut_kind(S, value_fn, kind):
    kk = kind_of(S)
    where = (kk[S.T] == kind).any(axis=1)
    S.cut(value_fn(S), where)


for t in (GRIP, SHORTS_END):
    cut_kind(cloth, lambda S, t=t: bone_t(S.R, S.W, "thigh") - t, 2)
for t in (SLEEVE_HEM, SLEEVE_END):
    cut_kind(cloth, lambda S, t=t: bone_t(S.R, S.W, "upperarm") - t, 1)
cut_kind(cloth, lambda S: (S.P - NECK_CUT) @ NECK_DIR, 0)
WAIST = 0.07
cloth.cut((cloth.P - HIP) @ T_SPINE / L_SPINE - WAIST, (kind_of(cloth)[cloth.T] != 1).all(axis=1))
arm_seam = lambda S: S.W[:, LIMB["arm"]].sum(axis=1) - 0.5  # noqa: E731
cloth.cut(arm_seam(cloth))
cloth.cut(cloth.W[:, LIMB["leg"]].sum(axis=1) - 0.5)


def trunk(S):
    return (S.W[:, LIMB["arm"]].sum(axis=1)[S.T] < 0.5001).all(axis=1) & (((S.P - HIP) @ T_SPINE / L_SPINE)[S.T] > WAIST - 1e-4).all(axis=1)


# every jersey pattern edge becomes a mesh edge, so the app can colour whole faces
for u in (0.195, 0.21, 0.24, 0.29, 0.3, 0.34, 0.41, 0.49, 0.56, 0.61, 0.67, 0.69, 0.81, 0.89, 0.9, 0.97):
    cloth.cut((cloth.P - HIP) @ T_SPINE / L_SPINE - u, trunk(cloth))
for deg in (32.86, -32.86, 20.5, 159.5, -80.0, -100.0):
    th = math.radians(deg)
    d = np.array([0, 0, 1.0]) * math.cos(th) + BACK * math.sin(th)
    cloth.cut((cloth.P - HIP) @ human._norm(np.cross(T_SPINE, d)), trunk(cloth))
cloth.cut(cloth.P[:, 2], trunk(cloth))
for c in (0.475, 0.625):
    for slope in (-1, 1):
        cloth.cut((cloth.P - HIP) @ (T_SPINE / L_SPINE) + 2.13 * slope * cloth.P[:, 2] - c, trunk(cloth))

kf = np.median(kind_of(cloth)[cloth.T], axis=1)
uf = (cloth.centre(cloth.P) - HIP) @ T_SPINE / L_SPINE
af = cloth.centre(cloth.W)[:, LIMB["arm"]].sum(axis=1) > 0.5
tt, ta = cloth.centre(bone_t(cloth.R, cloth.W, "thigh")[:, None])[:, 0], cloth.centre(bone_t(cloth.R, cloth.W, "upperarm")[:, None])[:, 0]
region = np.where(af, np.where(ta < SLEEVE_HEM, SLEEVE, HEM), np.where(uf > WAIST, JERSEY, np.where((kf == 2) & (tt > GRIP), GRIPPER, SHORTS)))
legs = cloth.centre(cloth.W)[:, LIMB["leg"]].sum(axis=1) > 0.5
region = np.where(legs & (region == JERSEY), SHORTS, region)
keep = ~(af & (ta > SLEEVE_END)) & ~(legs & (tt > SHORTS_END)) & (((cloth.centre(cloth.P) - NECK_CUT) @ NECK_DIR) < 0)
low = cloth.centre(cloth.W)[:, [BONES.index(b) for b in BONES if b[:2] in ("sh", "fo")]].sum(axis=1) > 0.5
fore = cloth.centre(cloth.W)[:, [BONES.index(b) for b in BONES if b[:2] in ("fo", "ha") and "foot" not in b]].sum(axis=1) > 0.5
region, = cloth.keep(keep & ~(low & (tt > SHORTS_END)) & ~(fore & (ta > SLEEVE_END)), region)


def rims(S, region, depth):
    """Folds every open edge inwards so hems have thickness."""
    count = {}
    for fi, t in enumerate(S.T):
        for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
            count.setdefault((min(a, b), max(a, b)), []).append((a, b, fi))
    edges = [v[0] for v in count.values() if len(v) == 1]
    verts = sorted({v for a, b, _ in edges for v in (a, b)})
    new = {v: len(S.P) + i for i, v in enumerate(verts)}
    for name in ("P", "N", "R", "W", "FW"):
        a = getattr(S, name)
        ext = a[verts] - S.N[verts] * depth if name == "P" else a[verts]
        setattr(S, name, np.concatenate([a, ext]))
    T, r = [], []
    for a, b, fi in edges:
        T += [[b, a, new[a]], [b, new[a], new[b]]]
        r += [region[fi]] * 2
    S.T = np.concatenate([S.T, np.array(T)])
    return np.concatenate([region, r])


region = rims(cloth, region, 0.006)
pieces.append((cloth.P, cloth.N, region, cloth.W, cloth.T))
print("cloth", len(cloth.P), len(cloth.T))

# ---------------------------------------------------------------- skin: head, arms, hands, legs, socks
skin = Surface(H.groups["body"]).decimate(0.45)
E = (H.rest[H.groups["joint-l-eye"][0]].mean(axis=0) + H.rest[H.groups["joint-r-eye"][0]].mean(axis=0)) / 2
Rh, th_ = H.G["head"]
EYE = Rh @ E + th_


def in_head(P):
    """Posed point -> the level head's frame, origin between the eyes."""
    return (P - EYE) @ Rh


cut_kind(skin, lambda S: bone_t(S.R, S.W, "shin") - SOCK_TOP, 2)
cut_kind(skin, lambda S: bone_t(S.R, S.W, "forearm") - 0.93, 1)
RF = human.rot([0, 0, 1], -math.degrees(pose.FOOT_PITCH))


def shoe_line(S):
    """Height above the line where the sock goes into the shoe (foot frame)."""
    ank = np.where(S.P[:, 2:] > 0, J["R"]["ankle"], J["L"]["ankle"])
    q = (S.P - ank) @ RF
    return q[:, 1] + 0.020 - 0.38 * q[:, 0]


cut_kind(skin, shoe_line, 2)
# fingerless gloves end at the first knuckle
fing = {i: [H.names.index(f"finger{i}-{j}.{s}") for j in (1, 2, 3) for s in "LR"] for i in range(1, 6)}


def finger_end(S):
    v = np.full(len(S.P), -1.0)
    right = S.R[:, 2] > 0
    for i in range(1, 6):
        w = S.FW[:, fing[i]].sum(axis=1)
        t = np.where(right, along(S.R, H.head[f"finger{i}-1.R"], H.head[f"finger{i}-2.R"]), along(S.R, H.head[f"finger{i}-1.L"], H.head[f"finger{i}-2.L"]))
        v = np.where(w > 0.5, t - 0.72, v)
    return v


skin.cut(finger_end(skin))
hh = in_head(skin.P)
head_w = skin.W[:, BONES.index("head")]
hair_line = lambda q: np.minimum(-(q[:, 0] + 0.088 + 0.25 * np.maximum(q[:, 1], -0.02)), q[:, 1] + 0.062)  # noqa: E731
skin.cut(np.where(head_w > 0.5, hair_line(in_head(skin.P)), -1))
tk_, ts = skin.centre(bone_t(skin.R, skin.W, "thigh")[:, None])[:, 0], skin.centre(bone_t(skin.R, skin.W, "shin")[:, None])[:, 0]
tu, tf = skin.centre(bone_t(skin.R, skin.W, "upperarm")[:, None])[:, 0], skin.centre(bone_t(skin.R, skin.W, "forearm")[:, None])[:, 0]
cw = skin.centre(skin.W)


def wsum(*names):
    return cw[:, [BONES.index(b) for b in BONES if b.split(".")[0] in names]].sum(axis=1)


isleg, isarm = wsum("thigh", "shin", "foot") > 0.5, wsum("upperarm", "forearm", "hand") > 0.5
ishead = wsum("head") > 0.5
hc = skin.centre(in_head(skin.P))
fe = skin.centre(finger_end(skin)[:, None])[:, 0]
lipw = skin.centre(skin.FW[:, [i for i, n in enumerate(H.names) if n.startswith("oris")]].sum(axis=1)[:, None])[:, 0]
region = np.full(len(skin.T), SKIN)
region[isleg & (ts > SOCK_TOP)] = SOCK
region[isarm & (tf > 0.93) & (fe < 0)] = GLOVE
region[ishead & (hair_line(hc) > 0)] = HAIR
region[ishead & (lipw > 0.62) & (np.abs(hc[:, 2]) < 0.026)] = LIP
nc = (skin.centre(skin.P) - NECK_CUT) @ NECK_DIR
hidden = (isleg & (tk_ < SHORTS_END - 0.10)) | (isarm & (tu < SLEEVE_END - 0.12)) | (~isleg & ~isarm & ~ishead & (nc < -0.03)) | (ishead & (nc < -0.03))
# feet are inside the shoes, the crown inside the helmet, the mouth and eye sockets out of sight
foot = isleg & (ts > 0.7) & (skin.centre(shoe_line(skin)[:, None])[:, 0] < 0)
crown = ishead & (hc[:, 1] > 0.062 + 0.22 * hc[:, 0])
N0 = skin.centre(skin.N)
inside = ishead & (np.abs(hc[:, 2]) < 0.03) & (hc[:, 0] < -0.004) & (hc[:, 1] < -0.03) & (hc[:, 1] > -0.085) & (hc[:, 0] > -0.075)
region, = skin.keep(~hidden & ~foot & ~crown & ~inside, region)


def thicken(S, region, r, d):
    v = np.unique(S.T[region == r])
    edge = np.unique(S.T[region != r])
    w = np.ones(len(S.P)) * d
    w[edge] = d * 0.5
    S.P[v] += S.N[v] * w[v][:, None]


thicken(skin, region, SOCK, 0.0022)
thicken(skin, region, GLOVE, 0.0016)
thicken(skin, region, HAIR, 0.0045)

pieces.append((skin.P, skin.N, region, skin.W, skin.T))
print("skin", len(skin.P), len(skin.T))


# ---------------------------------------------------------------- things worn on the head
def add_part(part, bone, angle=50):
    vs, ts = corners(part.bm, lambda f: f[part.reg], angle)
    P = np.array([v[0][:] for v in vs])
    N = np.array([v[1][:] for v in vs])
    rv = np.array([v[2] for v in vs])
    W = np.zeros((len(P), len(BONES)))
    W[:, BONES.index(bone)] = 1
    T = np.array(ts)
    pieces.append((P, N, rv[T[:, 0]], W, T))
    print(bone, len(P), len(T))


full = Surface(H.groups["body"])
hq = in_head(full.P)
sk = hq[(full.W[:, BONES.index("head")] > 0.9) & (hq[:, 1] > 0.03)]
front, rear, top = sk[:, 0].max(), sk[:, 0].min(), sk[:, 1].max()
halfw = np.abs(sk[:, 2]).max()
CX, HX = (front + rear) / 2, (front - rear) / 2
print("skull", front, rear, top, halfw)
face_tree = BVHTree.FromPolygons(hq.tolist(), full.T.tolist())
TO_WORLD = Matrix(np.vstack([np.c_[Rh, EYE], [0, 0, 0, 1]]).tolist())

RIM = lambda x: 0.029 + 0.16 * x  # noqa: E731  (height of the helmet's edge along the head)


def helmet_point(u, v):
    """u: 0 front ... pi back round the right side ... 2 pi; v: 0 rim ... 1 crown. (point, vent depth 0..1)"""
    c, s = math.cos(u), math.sin(u)
    a = v * math.pi / 2
    tuck = 1 - 0.075 * max(0, 1 - v / 0.30) ** 2                                   # the edge curls in to the head
    rx = (HX + (0.019 if c > 0 else 0.019 + 0.034 * (-c) ** 1.5 * (1 - 0.4 * v))) * tuck   # short tail
    rz = (halfw + 0.0165 - 0.006 * max(0, -c)) * tuck
    x = CX + rx * c * math.cos(a) ** 0.86
    z = rz * s * math.cos(a) ** 0.80
    base = RIM(x)
    crown = top + 0.021
    y = base + (crown - base) * math.sin(a) ** 0.92
    return Vector((x, y, z))


def vent_field(p):
    """> 0 inside a vent: long slots running front to back, wider at the front."""
    best = -1.0
    h = (p.y - RIM(p.x)) / (top + 0.021 - RIM(p.x))
    for zc, x0, x1, w in ((0.0, 0.040, -0.060, 0.0105), (0.0, -0.088, -0.200, 0.0100), (0.034, 0.034, -0.070, 0.0100), (0.036, -0.096, -0.200, 0.0095),
                          (0.066, 0.008, -0.064, 0.0090), (0.066, -0.088, -0.170, 0.0085)):
        x0, x1 = x0 + 0.0, x1
        t = min(max((x0 - p.x) / (x0 - x1), 0), 1)
        zz = zc * (1 - 0.25 * t)
        dx = max(p.x - x0, x1 - p.x, 0)
        d = math.hypot(dx, abs(p.z) - zz)
        ww = w * (1.15 - 0.5 * t)
        best = max(best, 1 - d / ww)
    return best if h > 0.22 else -1.0


def build_helmet():
    NU, NV = 80, 24
    pts = [[helmet_point(2 * math.pi * i / NU, (j / NV) ** 0.92) for i in range(NU)] for j in range(NV)]
    P, val = [], []
    for row in pts:
        for p in row:
            P.append(p)
            val.append(vent_field(p))
    P.append(helmet_point(0, 1.0))
    val.append(vent_field(P[-1]))
    T = []
    for j in range(NV - 1):
        for i in range(NU):
            a, b = j * NU + i, j * NU + (i + 1) % NU
            c, d = a + NU, b + NU
            T += [[a, c, b], [b, c, d]]
    for i in range(NU):
        T.append([(NV - 1) * NU + i, len(P) - 1, (NV - 1) * NU + (i + 1) % NU])
    S = Surface.__new__(Surface)
    S.P = np.array([p[:] for p in P])
    S.T = np.array(T)
    if np.einsum("i,i", np.cross(S.P[T[0][1]] - S.P[T[0][0]], S.P[T[0][2]] - S.P[T[0][0]]), S.P[T[0][0]] - [CX, 0.05, 0]) < 0:
        S.T = S.T[:, [0, 2, 1]]
    S.R = S.W = S.FW = np.zeros((len(P), 1))
    S.normals()
    S.R = np.array(val)[:, None]
    S.cut(S.R[:, 0])
    val = S.R[:, 0]
    # the shell swells a touch beside each vent; the vents sink in with steep walls
    reg = np.where(S.centre(S.R)[:, 0] > 0, VENT, HELMET)
    depth = np.clip(val / 0.35, 0, 1) * 0.013
    S.P = S.P - S.N * depth[:, None]
    # a crease line round the shell, above the rim
    S.normals()
    reg = rims_simple(S, reg)
    return S, reg


def rims_simple(S, reg):
    S.W = S.FW = np.zeros((len(S.P), 1))
    r = rims(S, reg, 0.016)
    r[len(reg):] = STRAP
    return r


hs, hreg = build_helmet()
Pw = hs.P @ Rh.T + EYE
Nw = hs.N @ Rh.T
Wh = np.zeros((len(Pw), len(BONES)))
Wh[:, BONES.index("head")] = 1
pieces.append((Pw, Nw, hreg, Wh, hs.T))
print("helmet", len(Pw), len(hs.T))

worn = Part()


def cheek(x, y, s, off=0.0016):
    """Point on the side of the face at head coordinates (x, y)."""
    loc, *_ = face_tree.ray_cast(Vector((x, y, 0.16 * s)), Vector((0, 0, -s)))
    return Vector((x, y, (loc.z if loc else 0.05 * s) + off * s))


for s in (-1, 1):
    for x0 in (-0.048, -0.118):
        a = Vector((x0, RIM(x0) + 0.004, 0))
        b = Vector((-0.076, -0.062, 0))
        path = [cheek(*(a.lerp(b, t))[:2], s) for t in (0, 0.2, 0.4, 0.6, 0.8, 1)]
        worn.add(sweep([(*p, 0.0055, 0.0011) for p in path], 6, 2, 3, Vector((1, 0, 0))), STRAP)
    b = [cheek(-0.076, -0.062, s), cheek(-0.066, -0.085, s), cheek(-0.054, -0.103, s)]
    b.append(Vector((-0.046, b[-1].y - 0.010, b[-1].z * 0.55)))
    b.append(Vector((-0.044, b[-1].y - 0.002, 0)))
    worn.add(sweep([(*p, 0.0055, 0.0013) for p in b], 6, 3, 3, Vector((1, 0, 0))), STRAP)

# glasses: one wrap-around shield, a frame bar along the top and arms to the ears
bx = max((face_tree.ray_cast(Vector((0.2, y, 0)), Vector((-1, 0, 0)))[0] or Vector((0, 0, 0))).x for y in (0.012, 0.018, 0.024))
X0 = bx + 0.0055


def lens_at(t, k, off=0.0):
    z = 0.0685 * math.sin(t * 1.30) / math.sin(1.30)
    x = X0 - 0.052 * abs(t) ** 2.5 + 0.0035 * (1 - abs(2 * k - 1) ** 2) + off
    y1 = 0.0235 - 0.003 * t * t
    y0 = -0.031 + 0.021 * math.exp(-(t / 0.17) ** 2) + 0.018 * abs(t) ** 3.5
    return Vector((x, y0 + (y1 - y0) * k, z + off * 0.4 * t))


def lens(bm):
    nt, nk = 40, 8
    outer = [[bm.verts.new(lens_at(2 * i / nt - 1, j / nk)) for j in range(nk + 1)] for i in range(nt + 1)]
    inner = [[bm.verts.new(lens_at(2 * i / nt - 1, j / nk, -0.0018)) for j in range(nk + 1)] for i in range(nt + 1)]
    for g in (outer, inner):
        for i in range(nt):
            for j in range(nk):
                bm.faces.new((g[i][j], g[i + 1][j], g[i + 1][j + 1], g[i][j + 1]))
    loop = [(i, 0) for i in range(nt)] + [(nt, j) for j in range(nk)] + [(i, nk) for i in range(nt, 0, -1)] + [(0, j) for j in range(nk, 0, -1)]
    for a, b in zip(loop, loop[1:] + loop[:1]):
        bm.faces.new((outer[a[0]][a[1]], outer[b[0]][b[1]], inner[b[0]][b[1]], inner[a[0]][a[1]]))


worn.add(lens, LENS)
worn.add(sweep([(*lens_at(t, 1.0, 0.0002), 0.0023, 0.0026) for t in np.linspace(-1, 1, 15)], 8, 1, 2.5, Vector((0, 1, 0))), FRAME)
for s in (-1, 1):
    e = lens_at(s, 0.80)
    worn.add(sweep([(*e, 0.0055, 0.0014), (-0.045, 0.012, e.z + 0.006 * s, 0.0038, 0.0014), (-0.085, 0.009, e.z + 0.010 * s, 0.0026, 0.0014)], 8, 3, 3, Vector((0, 1, 0))), FRAME)
worn.bm.transform(TO_WORLD)
add_part(worn, "head")

# ---------------------------------------------------------------- shoes and pedals
for s, tag in ((-1, "L"), (1, "R")):
    # the shoe is wrapped round the real foot, section by section
    fq = (full.P[full.W[:, BONES.index(f"foot.{tag}")] > 0.5] - J[tag]["ankle"]) @ RF
    x0, x1 = fq[:, 0].min(), fq[:, 0].max()
    rows = []
    for x in np.linspace(x0 + 0.012, x1 - 0.022, 9):
        q = fq[np.abs(fq[:, 0] - x) < 0.011]
        q = q[q[:, 1] < 0.02]
        lo, hi = q[:, 1].min() - 0.002, min(q[:, 1].max(), 0.006 - 0.10 * max(0, x)) + 0.0055
        low = q[q[:, 1] < hi - 0.01]
        z0, z1 = low[:, 2].min() - 0.0035, low[:, 2].max() + 0.0035
        rows.append([x, (lo + hi) / 2, (z0 + z1) / 2, (z1 - z0) / 2, (hi - lo) / 2])
    f, l = rows[0], rows[-1]
    rows = [[f[0] - 0.013, f[1] - 0.002, f[2], f[3] * 0.62, f[4] * 0.72]] + rows
    rows += [[l[0] + 0.018, l[1] - 0.001, l[2], l[3] * 0.80, l[4] * 0.78], [l[0] + 0.029, l[1] - 0.003, l[2], l[3] * 0.42, l[4] * 0.42]]
    sh = Part()
    sh.add(sweep(rows, 24, 2, 2.35), SHOE)
    bottom = min(r[1] - r[4] for r in rows[2:-2])
    sh.add(sweep([(r[0], bottom + 0.001, r[2], r[3] * 0.93, 0.0050) for r in rows], 16, 2, 3), SOLE)

    def over(x, ang, lift):
        """Point on the shoe at x, `ang` degrees either side of its ridge."""
        i = next(i for i in range(len(rows) - 1) if rows[i + 1][0] >= x)
        t = (x - rows[i][0]) / (rows[i + 1][0] - rows[i][0])
        _, cy_, cz_, hw, hd = [u + (v - u) * t for u, v in zip(rows[i], rows[i + 1])]
        c_, s_ = math.cos(math.radians(ang)), math.sin(math.radians(ang))
        e = 2 / 2.35
        return (x, cy_ + (hd + lift) * abs(c_) ** e, cz_ + (hw + lift) * math.copysign(abs(s_) ** e, s_))
    for x in (0.066, 0.098):
        sh.add(sweep([(*over(x - abs(g) * 0.00012, g, 0.0008), 0.0055, 0.0016) for g in range(-75, 76, 15)], 6, 1, 3, Vector((1, -0.35, 0))), GRIPPER)
    sh.add(common.ball(over(0.066, 32 * s, 0.002), (0.0105, 0.0050, 0.0105), 16, 6), SOLE)
    print("sole bottom", bottom - 0.004, "length", rows[-1][0] - rows[0][0])
    sh.bm.transform(Matrix.Translation(Vector(J[tag]["ankle"])) @ Matrix.Rotation(-pose.FOOT_PITCH, 4, 'Z'))
    add_part(sh, f"foot.{tag}", 45)
    pd = Part()
    a = math.radians(pose.CRANK)
    pc = Vector((0.17 * math.cos(a), 0.29 + 0.17 * math.sin(a), 0.112 * s))
    pd.add(sweep([(-.034, 0, 0, .020, .006), (0, 0, 0, .028, .0085), (.030, .001, 0, .024, .006)], 12, 2, 4), SOLE)
    pd.bm.transform(Matrix.Translation(pc) @ Matrix.Rotation(-pose.FOOT_PITCH, 4, 'Z'))
    add_part(pd, f"foot.{tag}", 45)

# ---------------------------------------------------------------- wordmarks, projected onto the kit
cloth_tree = BVHTree.FromPolygons(cloth.P.tolist(), cloth.T.tolist())


def print_on_kit(body, size, centre, x_axis, y_axis, shear=0.2, reach=0.3):
    x_axis, y_axis = Vector(x_axis).normalized(), Vector(y_axis)
    y_axis = (y_axis - x_axis * y_axis.dot(x_axis)).normalized()
    n = x_axis.cross(y_axis)
    vs, ts = text_mesh(body, size, bold=0.03, shear=shear, max_edge=0.011)
    P, N, W = [], [], []
    for v in vs:
        o = Vector(centre) + x_axis * v.x + y_axis * v.y + n * reach
        loc, _, fi, _ = cloth_tree.ray_cast(o, -n, 2 * reach)
        if loc is None:
            return print("  text missed the cloth", body, centre)
        t = cloth.T[fi]
        w = 1 / (np.linalg.norm(cloth.P[t] - np.array(loc), axis=1) + 1e-6)
        w /= w.sum()
        nn = human._norm(w @ cloth.N[t])
        P.append(np.array(loc) + nn * 0.0011)
        N.append(nn)
        W.append(w @ cloth.W[t])
    pieces.append((np.array(P), np.array(N), np.full(len(ts), LOGO), np.array(W), np.array(ts)))


def spine(u, dorsal=0.0, z=0.0):
    return HIP + T_SPINE * (u * L_SPINE) + BACK * dorsal + np.array([0, 0, z])


print_on_kit("PEDLY", 0.080, spine(0.80), (0, 0, 1), T_SPINE)
print_on_kit("PEDLY", 0.030, spine(0.93, 0, -0.07), (0, 0, -1), T_SPINE)
for s, tag in ((-1, "L"), (1, "R")):
    h, kn = J[tag]["hip"], J[tag]["knee"]
    d = human._norm(kn - h)
    up = human._norm(np.array([-d[1], d[0], 0]))
    print_on_kit("PEDLY", 0.066, h * 0.52 + kn * 0.48, d * s, up)

# ---------------------------------------------------------------- write
allP = np.concatenate([p[0] for p in pieces])
off = np.cumsum([0] + [len(p[0]) for p in pieces])
allT = np.concatenate([p[4] + o for p, o in zip(pieces, off)])
occ = bmesh.new()
_me = bpy.data.meshes.new("all")
_me.from_pydata(allP.tolist(), [], allT.tolist())
occ.from_mesh(_me)
ao = ao_function([occ], 0.08, strength=0.6, rays=20)
verts_out, tris_out = [], []
for (P, N, r, W, T) in pieces:
    shade = [ao(Vector(p), Vector(n)) for p, n in zip(P, N)]
    index = {}
    for t, rr in zip(T, r):
        ids = []
        for v in t:
            if (v, rr) not in index:
                index[(v, rr)] = len(verts_out)
                top4 = np.argsort(-W[v])[:4]
                w = W[v][top4]
                q = np.round(w / w.sum() * 255).astype(int)
                q[0] += 255 - q.sum()
                verts_out.append((P[v], N[v], int(rr), top4, q, max(0, min(255, round(shade[v] * 255)))))
            ids.append(index[(v, rr)])
        tris_out.append(ids)
with open(OUT, "wb") as fh:
    fh.write(b"PRDR" + struct.pack("<I", 2))
    # bind joints: legs L, R (hip, knee, ankle, foot pitch), arms L, R (shoulder, elbow, wrist), hip, shoulder, neck
    for t in "LR":
        fh.write(struct.pack("<10f", *J[t]["hip"], *J[t]["knee"], *J[t]["ankle"], pose.FOOT_PITCH))
    for t in "LR":
        fh.write(struct.pack("<9f", *J[t]["shoulder"], *J[t]["elbow"], *J[t]["wrist"]))
    fh.write(struct.pack("<9f", *HIP, *SHOULDER, *NECK))
    fh.write(struct.pack("<II", len(verts_out), len(tris_out)))
    for (p, n, r, b, q, a) in verts_out:
        fh.write(struct.pack("<6f", *p, *n) + struct.pack("<B4B4BB2x", r, *[int(x) for x in b], *[int(x) for x in q], a))
    for t in tris_out:
        fh.write(struct.pack("<3I", *t))
print("total", len(verts_out), "verts", len(tris_out), "tris; hip", HIP, "shoulder", SHOULDER, "neck", NECK)
print({t: {k: np.round(v, 3).tolist() for k, v in J[t].items()} for t in "R"})
