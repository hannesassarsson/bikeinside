"""Builds Pedly's rider (body, helmet, glasses, shoes) in Blender and writes
BikeinsideCore/Sources/BikeinsideCore/Resources/rider.bin.

Run with Blender's Python module (pip install bpy):

    python build_rider.py [output.bin]

Coordinates are the bike frame the app uses: +X forward, +Y up, +Z right, metres,
for a 180 cm rider seated on the hoods. The body is one metaball surface (so the
joints blend like a real body), skinned to a 14-bone skeleton with Blender's heat
weights; the app poses it with the same joints the old part-based rider used.

Each face carries a region (jersey, shorts, skin, helmet …); the app colours the
regions from the rider's kit, so one model serves every look.
"""

import math
import struct
import sys

import bpy  # noqa: I001  (bpy first: it provides bmesh and mathutils)
import bmesh
from mathutils import Matrix, Quaternion, Vector

OUT = sys.argv[1] if len(sys.argv) > 1 else "rider.bin"

# ---------------------------------------------------------------- regions
JERSEY, SHORTS, SKIN, HAIR, HELMET, LENS, STRAP, SOCK, SHOE, GLOVE, SLEEVE, VENT, FRAME, HEM, SOLE, GRIPPER = range(16)

# ---------------------------------------------------------------- bind pose (bike frame)
HIP = Vector((-0.16, 0.90, 0.0))
SHOULDER = Vector((0.27, 1.29, 0.0))
NECK = Vector((0.355, 1.385, 0.0))
SHW = 0.185
HEAD = NECK + Vector((0.055, 0.075, 0.0))  # head centre
FOOT_PITCH = 0.16


def side_v(v, s):
    return Vector((v[0], v[1], v[2] * s))


LEGS = {s: dict(hip=Vector((-0.16, 0.90, 0.10 * s)), knee=Vector((0.18636, 0.61271, 0.105 * s)),
                ankle=Vector((0.055, 0.19278, 0.11 * s))) for s in (-1, 1)}
ARMS = {s: dict(shoulder=Vector((0.27, 1.29, SHW * s)), elbow=Vector((0.29397, 0.98155, 0.26674 * s)),
                hand=Vector((0.56, 0.86, 0.20 * s))) for s in (-1, 1)}

SPINE = (SHOULDER - HIP)
T = SPINE.normalized()                       # along the spine, hips -> shoulders
B = Vector((0, 0, 1)).cross(T).normalized()  # up and back (dorsal)
Z = Vector((0, 0, 1))

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def link(obj):
    scene.collection.objects.link(obj)
    return obj


# ---------------------------------------------------------------- body as metaballs
mb = bpy.data.metaballs.new("body")
mb.resolution = 0.0055
mb.threshold = 0.6
body_mb = link(bpy.data.objects.new("body_mb", mb))
K = 0.6726  # surface radius / element radius for stiffness 2, threshold 0.6


def frame_quat(x, y):
    x = x.normalized()
    y = (y - x * x.dot(y)).normalized()
    z = x.cross(y)
    m = Matrix((x, y, z)).transposed()
    return m.to_quaternion()


def ball(c, r, stiff=2.0):
    e = mb.elements.new(type='BALL')
    e.co = c
    e.radius = r / K
    e.stiffness = stiff
    return e


def capsule(a, b, r, stiff=2.0, up=None):
    a, b = Vector(a), Vector(b)
    d = b - a
    e = mb.elements.new(type='CAPSULE')
    e.co = (a + b) / 2
    e.radius = r / K
    e.size_x = d.length / 2
    e.rotation = frame_quat(d, up or (Vector((0, 1, 0)) if abs(d.normalized().y) < 0.9 else Vector((1, 0, 0))))
    e.stiffness = stiff
    return e


def ellipsoid(c, axes, x=Vector((1, 0, 0)), y=Vector((0, 1, 0)), stiff=2.0):
    e = mb.elements.new(type='ELLIPSOID')
    e.co = c
    e.radius = 1.0
    e.size_x, e.size_y, e.size_z = (a / K for a in axes)
    e.rotation = frame_quat(x, y)
    e.stiffness = stiff
    return e


L = SPINE.length


def tp(u, back=0.0, z=0.0):
    """Point on the torso: u along the spine (0 hips, 1 shoulders), offset to the back and side."""
    return HIP + T * (u * L) + B * back + Z * z


# torso masses (axes: along spine, depth, width)
ellipsoid(tp(0.04, 0.0), (0.10, 0.095, 0.14), T, B)            # pelvis
ellipsoid(tp(0.33, -0.012), (0.15, 0.088, 0.128), T, B)        # abdomen
ellipsoid(tp(0.66, -0.01), (0.17, 0.106, 0.158), T, B)         # rib cage / chest
ellipsoid(tp(0.74, 0.03), (0.15, 0.07, 0.172), T, B)           # lats / upper back
ellipsoid(tp(0.86, -0.045, 0.0), (0.08, 0.05, 0.13), T, B)     # pecs
for s in (-1, 1):
    ellipsoid(tp(0.02, 0.035, 0.068 * s), (0.075, 0.07, 0.064), T, B)   # glutes
    ball(ARMS[s]["shoulder"] + Vector((0.0, -0.005, 0)), 0.058)          # deltoid
    capsule(tp(0.93, 0.03, 0.05 * s), ARMS[s]["shoulder"] + Vector((-0.01, 0.025, -0.03 * s)), 0.04)  # trapezius
capsule(tp(0.95, 0.015), NECK + Vector((0.0, 0.0, 0)), 0.056)    # neck

# head: skull, jaw, chin, nose, ears
def hp(x, y, z):
    return HEAD + Vector((x, y, z))


ellipsoid(hp(0, 0, 0), (0.096, 0.1, 0.078))
ellipsoid(hp(0.06, -0.058, 0), (0.05, 0.042, 0.05))
ball(hp(0.085, -0.085, 0), 0.022)
ellipsoid(hp(0.1, -0.012, 0), (0.022, 0.016, 0.012), stiff=2.5)
for s in (-1, 1):
    ellipsoid(hp(-0.005, -0.008, 0.078 * s), (0.016, 0.026, 0.008), stiff=2.5)

# legs
for s in (-1, 1):
    h, k, a = LEGS[s]["hip"], LEGS[s]["knee"], LEGS[s]["ankle"]
    dt = (k - h).normalized()
    ft = Vector((-dt.y, dt.x, 0))           # front of the thigh
    ds = (a - k).normalized()
    fs = Vector((-ds.y, ds.x, 0))           # front of the shin
    capsule(h + dt * 0.04, k, 0.056)
    ellipsoid(h.lerp(k, 0.42) + ft * 0.018 + Vector((0, 0, 0.008 * s)), (0.17, 0.062, 0.066), dt, ft)   # quads
    ellipsoid(h.lerp(k, 0.45) - ft * 0.022, (0.16, 0.055, 0.058), dt, ft)                               # hamstrings
    ellipsoid(h.lerp(k, 0.8) + ft * 0.02 - Vector((0, 0, 0.012 * s)), (0.07, 0.04, 0.045), dt, ft)      # vastus medialis
    ball(k + ft * 0.006, 0.05)                                                                          # knee
    capsule(k, a, 0.036)
    ellipsoid(k.lerp(a, 0.3) - fs * 0.022, (0.12, 0.05, 0.048), ds, fs)                                  # calf
    ball(a, 0.034)

# arms and hands
for s in (-1, 1):
    sh, el, hd = ARMS[s]["shoulder"], ARMS[s]["elbow"], ARMS[s]["hand"]
    du = (el - sh).normalized()
    df = (hd - el).normalized()
    fwd = Vector((1, 0, 0))
    capsule(sh, el, 0.043)
    ellipsoid(sh.lerp(el, 0.5) + (fwd - du * du.dot(fwd)).normalized() * 0.012, (0.1, 0.04, 0.038), du, fwd)   # biceps
    ellipsoid(sh.lerp(el, 0.42) - (fwd - du * du.dot(fwd)).normalized() * 0.014, (0.11, 0.04, 0.04), du, fwd)  # triceps
    ball(el, 0.036)
    capsule(el, hd - df * 0.05, 0.03)
    ellipsoid(el.lerp(hd, 0.25), (0.08, 0.042, 0.036), df, Vector((0, 1, 0)))                                  # forearm muscle
    # fist gripping the hood: palm and curled fingers
    ellipsoid(hd + Vector((-0.005, 0.012, 0)), (0.048, 0.03, 0.04), df, Vector((0, 1, 0)), stiff=2.2)
    capsule(hd + Vector((0.02, -0.005, -0.03 * s)), hd + Vector((0.02, -0.005, 0.03 * s)), 0.022, stiff=2.2)
    capsule(hd + Vector((-0.02, 0.0, -0.035 * s)), hd + Vector((0.01, -0.015, -0.04 * s)), 0.013, stiff=2.2)  # thumb

dg = bpy.context.evaluated_depsgraph_get()
raw = bpy.data.meshes.new_from_object(body_mb.evaluated_get(dg))
body = link(bpy.data.objects.new("body", raw))
bpy.data.objects.remove(body_mb)

# tidy the marching-cubes surface and bring it to a real-time budget
bm = bmesh.new()
bm.from_mesh(raw)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0008)
for _ in range(3):
    bmesh.ops.smooth_vert(bm, verts=bm.verts, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
bm.to_mesh(raw)
bm.free()
dec = body.modifiers.new("dec", 'DECIMATE')
dec.ratio = 1.0
nfaces = len(raw.polygons)
dec.ratio = min(1.0, 7000 / max(nfaces, 1))
dg = bpy.context.evaluated_depsgraph_get()
me = bpy.data.meshes.new_from_object(body.evaluated_get(dg))
body.modifiers.clear()
body.data = me
print("body faces", nfaces, "->", len(me.polygons))

# ---------------------------------------------------------------- skeleton
BONES = ["torso", "head", "thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R", "foot.R",
         "upperarm.L", "forearm.L", "hand.L", "upperarm.R", "forearm.R", "hand.R"]
# extra deform bones that move with an exported bone
ALIAS = {"pelvis": "torso", "spine": "torso", "neck": "torso"}

arm_data = bpy.data.armatures.new("rig")
rig = link(bpy.data.objects.new("rig", arm_data))
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode='EDIT')


def bone(name, head, tail, parent=None):
    b = arm_data.edit_bones.new(name)
    b.head, b.tail = head, tail
    b.roll = 0
    if parent:
        b.parent = arm_data.edit_bones[parent]
    return b


bone("pelvis", HIP, tp(0.4))
bone("spine", tp(0.4), tp(0.95), "pelvis")
bone("neck", tp(0.95), NECK, "spine")
bone("head", NECK, HEAD + Vector((0.01, 0.1, 0)), "neck")
# the torso proper is a non-deforming bone; "pelvis"/"spine"/"neck" deform for it
bone("torso", HIP + Vector((0, -0.05, 0)), HIP + Vector((0, -0.02, 0)))
for s, tag in ((-1, "L"), (1, "R")):
    lg, ar = LEGS[s], ARMS[s]
    bone(f"thigh.{tag}", lg["hip"], lg["knee"], "pelvis")
    bone(f"shin.{tag}", lg["knee"], lg["ankle"], f"thigh.{tag}")
    toe = lg["ankle"] + Vector((math.cos(-FOOT_PITCH), math.sin(-FOOT_PITCH), 0)) * 0.14
    bone(f"foot.{tag}", lg["ankle"], toe, f"shin.{tag}")
    bone(f"upperarm.{tag}", ar["shoulder"], ar["elbow"], "spine")
    bone(f"forearm.{tag}", ar["elbow"], ar["hand"] - (ar["hand"] - ar["elbow"]).normalized() * 0.03, f"upperarm.{tag}")
    hand_dir = (ar["hand"] - ar["elbow"]).normalized()
    bone(f"hand.{tag}", ar["hand"] - hand_dir * 0.03, ar["hand"] + hand_dir * 0.05, f"forearm.{tag}")
arm_data.edit_bones["torso"].use_deform = False
bpy.ops.object.mode_set(mode='OBJECT')

# heat weights for the body
for o in scene.objects:
    o.select_set(False)
body.select_set(True)
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.parent_set(type='ARMATURE_AUTO')
print("weights:", [g.name for g in body.vertex_groups])

# ---------------------------------------------------------------- regions on the body
bm = bmesh.new()
bm.from_mesh(body.data)
deform = bm.verts.layers.deform.verify()
reg = bm.faces.layers.int.new("region")
groups = {g.index: g.name for g in body.vertex_groups}


def seg_t(p, a, b):
    d = b - a
    return max(0.0, min(1.0, (p - a).dot(d) / d.length_squared))


def seg_dist(p, a, b):
    t = seg_t(p, a, b)
    return (p - a.lerp(b, t)).length


def main_bone(v):
    best, bw = None, -1
    for gi, w in v[deform].items():
        if w > bw:
            best, bw = groups[gi], w
    return best or "spine"


def split_at(bone_name, a, b, t):
    """Cut the faces around a bone with a plane across it at parameter t (crisp hems)."""
    n = (b - a).normalized()
    co = a.lerp(b, t)
    faces = [f for f in bm.faces if any(main_bone(v) == bone_name for v in f.verts)]
    geom = list({v for f in faces for v in f.verts}) + list({e for f in faces for e in f.edges}) + faces
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=co, plane_no=n, dist=0.0005)


WAIST = 0.17
waist_co = tp(WAIST)
torso_faces = [f for f in bm.faces if all(main_bone(v) in ("pelvis", "spine") for v in f.verts)]
geom = list({v for f in torso_faces for v in f.verts}) + list({e for f in torso_faces for e in f.edges}) + torso_faces
bmesh.ops.bisect_plane(bm, geom=geom, plane_co=waist_co, plane_no=T, dist=0.0005)


def cut_torso(co, no):
    faces = [f for f in bm.faces if all(main_bone(v) in ("pelvis", "spine", "neck") for v in f.verts)]
    g = list({v for f in faces for v in f.verts}) + list({e for f in faces for e in f.edges}) + faces
    bmesh.ops.bisect_plane(bm, geom=g, plane_co=co, plane_no=no, dist=0.0003)


# every jersey pattern edge becomes a mesh edge, so the app can colour faces with crisp edges:
# bands across the spine (chest band, hoops, collar, pockets, zip) ...
for u in (0.195, 0.21, 0.24, 0.29, 0.3, 0.34, 0.41, 0.49, 0.56, 0.61, 0.67, 0.69, 0.81, 0.89, 0.9, 0.97):
    cut_torso(tp(u), T)
# ... planes through the spine for side panels, pockets and the zip ...
for deg in (32.86, -32.86, 20.5, 159.5, -80.0, -100.0):
    th = math.radians(deg)
    d = Z * math.cos(th) + B * math.sin(th)
    cut_torso(HIP, T.cross(d).normalized())
# ... the centre line (halves) and the diagonal sash (front and back slopes)
cut_torso(HIP, Z)
for c in (0.475, 0.625):
    for slope in (-1, 1):
        n = T / L + Z * (2.13 * slope)
        cut_torso(HIP + T * (c * L), n.normalized())
NECK_BASE = tp(0.95, 0.015)
NECK_DIR = (NECK - NECK_BASE).normalized()
NECK_CUT = NECK_BASE + NECK_DIR * 0.03
cut_torso(NECK_CUT, NECK_DIR)
for s, tag in ((-1, "L"), (1, "R")):
    lg, ar = LEGS[s], ARMS[s]
    split_at(f"thigh.{tag}", lg["hip"], lg["knee"], 0.80)
    split_at(f"thigh.{tag}", lg["hip"], lg["knee"], 0.87)
    split_at(f"shin.{tag}", lg["knee"], lg["ankle"], 0.72)
    split_at(f"upperarm.{tag}", ar["shoulder"], ar["elbow"], 0.48)
    split_at(f"upperarm.{tag}", ar["shoulder"], ar["elbow"], 0.56)
    split_at(f"forearm.{tag}", ar["elbow"], ar["hand"], 0.80)
# hair at the nape, below the helmet
head_faces = [f for f in bm.faces if any(main_bone(v) == "head" for v in f.verts)]
for co, no in ((HEAD + Vector((-0.04, 0, 0)), Vector((1, 0, 0))), (HEAD + Vector((0, -0.09, 0)), Vector((0, 1, 0)))):
    head_faces = [f for f in bm.faces if any(main_bone(v) == "head" for v in f.verts)]
    g = list({v for f in head_faces for v in f.verts}) + list({e for f in head_faces for e in f.edges}) + head_faces
    bmesh.ops.bisect_plane(bm, geom=g, plane_co=co, plane_no=no, dist=0.0003)
bm.normal_update()

# give the new (cut) vertices weights from their edge neighbours
for v in bm.verts:
    if not v[deform]:
        acc = {}
        for e in v.link_edges:
            o = e.other_vert(v)
            for gi, w in o[deform].items():
                acc[gi] = acc.get(gi, 0) + w
        tot = sum(acc.values()) or 1
        for gi, w in acc.items():
            v[deform][gi] = w / tot

for f in bm.faces:
    c = f.calc_center_median()
    names = [main_bone(v) for v in f.verts]
    nb = max(set(names), key=names.count)
    side = "L" if c.z < 0 else "R"
    s = -1 if c.z < 0 else 1
    r = SKIN
    if nb in ("pelvis", "spine", "neck"):
        u = (c - HIP).dot(T) / L
        rel = c - NECK_CUT
        if rel.dot(NECK_DIR) > 0 and (rel - NECK_DIR * rel.dot(NECK_DIR)).length < 0.085:
            r = SKIN
        else:
            r = JERSEY if u > WAIST else SHORTS
    elif nb == "head":
        rel = c - HEAD
        r = HAIR if (rel.x < -0.04 and rel.y > -0.09) else SKIN
    elif nb.startswith("thigh"):
        t = seg_t(c, LEGS[s]["hip"], LEGS[s]["knee"])
        r = SHORTS if t < 0.80 else (GRIPPER if t < 0.87 else SKIN)
    elif nb.startswith("shin"):
        t = seg_t(c, LEGS[s]["knee"], LEGS[s]["ankle"])
        r = SKIN if t < 0.72 else SOCK
    elif nb.startswith("foot"):
        r = SOCK
    elif nb.startswith("upperarm"):
        t = seg_t(c, ARMS[s]["shoulder"], ARMS[s]["elbow"])
        r = SLEEVE if t < 0.48 else (HEM if t < 0.56 else SKIN)
    elif nb.startswith("forearm"):
        t = seg_t(c, ARMS[s]["elbow"], ARMS[s]["hand"])
        r = SKIN if t < 0.80 else GLOVE
    elif nb.startswith("hand"):
        r = GLOVE
    f[reg] = r

# ---------------------------------------------------------------- export helpers
verts_out = []   # (pos, normal, region, [(bone, w)])
tris_out = []


def add_bmesh(bmx, region_of, weights_of):
    """Appends a bmesh, splitting vertices where regions meet so colour edges stay crisp."""
    bmx.normal_update()
    bmesh.ops.triangulate(bmx, faces=bmx.faces)
    index = {}
    for f in bmx.faces:
        r = region_of(f)
        ids = []
        for v in f.verts:
            key = (v.index, r)
            if key not in index:
                index[key] = len(verts_out)
                verts_out.append((v.co.copy(), v.normal.copy(), r, weights_of(v)))
            ids.append(index[key])
        tris_out.append(ids)


bm.verts.index_update()


def body_weights(v):
    acc = {}
    for gi, w in v[deform].items():
        name = groups[gi]
        name = ALIAS.get(name, name)
        if name in BONES and w > 0.002:
            acc[name] = acc.get(name, 0) + w
    top = sorted(acc.items(), key=lambda kv: -kv[1])[:4]
    tot = sum(w for _, w in top) or 1
    return [(BONES.index(n), w / tot) for n, w in top] or [(0, 1.0)]


add_bmesh(bm, lambda f: f[reg], body_weights)
bm.free()
print("body verts", len(verts_out), "tris", len(tris_out))

# ---------------------------------------------------------------- shoes
def loft(bmx, rings, sides, region_fn, cap_start=True, cap_end=True):
    """rings: list of (center, half_width_z, half_height, top_offset) along +X."""
    loops = []
    for (c, w, h) in rings:
        loop = []
        for i in range(sides):
            th = 2 * math.pi * i / sides
            loop.append(bmx.verts.new(c + Vector((0, math.sin(th) * h, math.cos(th) * w))))
        loops.append(loop)
    for a, b in zip(loops, loops[1:]):
        for i in range(sides):
            j = (i + 1) % sides
            f = bmx.faces.new((a[i], a[j], b[j], b[i]))
            region_fn(f)
    if cap_start:
        region_fn(bmx.faces.new(list(reversed(loops[0]))))
    if cap_end:
        region_fn(bmx.faces.new(loops[-1]))
    return loops


def shoe(s):
    bmx = bmesh.new()
    rl = bmx.faces.layers.int.new("region")
    def tag(r):
        def f(face):
            face[rl] = r
        return f
    rings = [
        (Vector((-0.085, -0.03, 0)), 0.033, 0.035),
        (Vector((-0.06, -0.022, 0)), 0.04, 0.05),
        (Vector((-0.02, -0.025, 0)), 0.045, 0.052),
        (Vector((0.03, -0.038, 0)), 0.047, 0.043),
        (Vector((0.08, -0.047, 0)), 0.046, 0.034),
        (Vector((0.125, -0.054, 0)), 0.04, 0.025),
        (Vector((0.155, -0.058, 0)), 0.026, 0.017),
    ]
    loft(bmx, rings, 16, tag(SHOE))
    # sole plate
    sole = bmesh.ops.create_cube(bmx, size=1.0)
    for v in sole["verts"]:
        v.co = Vector((v.co.x * 0.25 + 0.035, v.co.y * 0.014 - 0.08, v.co.z * 0.082))
        if v.co.x > 0.12:
            v.co.z *= 0.6
    for f in {f for v in sole["verts"] for f in v.link_faces}:
        f[rl] = SOLE
    # dial and heel cup accents
    dial = bmesh.ops.create_cone(bmx, cap_ends=True, segments=12, radius1=0.016, radius2=0.014, depth=0.012)
    for v in dial["verts"]:
        x, y, z = v.co
        v.co = Vector((x + 0.005, z + 0.032, y + 0.0))
        v.co = Matrix.Rotation(0.5, 3, 'Z') @ v.co
    for f in {f for v in dial["verts"] for f in v.link_faces}:
        f[rl] = SOLE
    for f in bmx.faces:
        if f[rl] == 0:
            f[rl] = SHOE
    bmesh.ops.subdivide_edges(bmx, edges=[e for e in bmx.edges if all(f[rl] == SHOE for f in e.link_faces)], cuts=1, use_grid_fill=True, smooth=0.6)
    # place: ankle + Rz(-pitch)
    m = Matrix.Translation(LEGS[s]["ankle"]) @ Matrix.Rotation(-FOOT_PITCH, 4, 'Z')
    bmx.transform(m)
    bmx.verts.index_update()
    for f in bmx.faces:
        f.smooth = True
    bone_i = BONES.index("foot.L" if s < 0 else "foot.R")
    add_bmesh(bmx, lambda f: f[rl], lambda v: [(bone_i, 1.0)])
    bmx.free()


for s in (-1, 1):
    shoe(s)

# ---------------------------------------------------------------- helmet
def helmet():
    bmx = bmesh.new()
    rl = bmx.faces.layers.int.new("region")
    bmesh.ops.create_uvsphere(bmx, u_segments=40, v_segments=22, radius=1.0)
    keep = []
    for v in bmx.verts:
        x, y, z = v.co  # unit sphere, Blender's is Z-up: rotate (not mirror) so Y is up
        p = Vector((x, z, -y))
        # aero road shape: long tail to the back, flatter top, wider at the temples
        sx = 0.165 if p.x < 0 else 0.132
        q = Vector((p.x * sx, p.y * 0.108, p.z * (0.104 - 0.008 * max(0, -p.x))))
        if p.x < 0:
            q.y -= (p.x ** 2) * 0.022          # tail drops a little
        v.co = hp(-0.01, 0.022, 0) + q
    # cut the bottom with a plane that rises toward the forehead (rim above the glasses, low at the nape)
    plane_no = Vector((-0.327, 1, 0)).normalized()
    plane_co = hp(0.0, -0.001, 0)
    res = bmesh.ops.bisect_plane(bmx, geom=bmx.verts[:] + bmx.edges[:] + bmx.faces[:], plane_co=plane_co, plane_no=plane_no,
                                 clear_inner=True)
    # thickness: an inner shell joined at the rim
    rim = [e for e in bmx.edges if e.is_boundary]
    ret = bmesh.ops.extrude_edge_only(bmx, edges=rim)
    new_verts = [v for v in ret["geom"] if isinstance(v, bmesh.types.BMVert)]
    for v in new_verts:
        d = (v.co - hp(0, 0.02, 0))
        v.co = v.co - d.normalized() * 0.012
    for f in bmx.faces:
        f[rl] = HELMET
    bmx.normal_update()
    # vents: dark slots following the shell's curve
    def slot(center, half, rot):
        r = bmesh.ops.create_uvsphere(bmx, u_segments=12, v_segments=6, radius=1.0)
        m = Matrix.Translation(center) @ rot @ Matrix.Diagonal((*half, 1.0))
        for v in r["verts"]:
            v.co = m @ v.co
        for f in {f for v in r["verts"] for f in v.link_faces}:
            f[rl] = VENT
    top = lambda z: 0.022 + 0.108 * math.sqrt(max(0.0, 1 - (z / 0.104) ** 2))
    for zc in (-0.066, -0.024, 0.024, 0.066):
        y = top(zc) - 0.004
        dydz = -0.108 * (zc / 0.104 ** 2) / math.sqrt(max(1e-4, 1 - (zc / 0.104) ** 2))
        roll = math.atan(dydz)
        for xc, hl in ((0.035, 0.04), (-0.055, 0.035)):
            yy = y - (xc / 0.15) ** 2 * 0.03
            pitch = -xc / 0.15 * 0.5
            rot = Matrix.Rotation(roll, 4, 'X') @ Matrix.Rotation(pitch, 4, 'Z')
            slot(hp(xc - 0.01, yy, zc), (hl, 0.007, 0.0095), rot)
    slot(hp(0.118, 0.06, 0), (0.012, 0.012, 0.055), Matrix.Rotation(-0.6, 4, 'Z'))  # brow vent
    # a darker rim band
    for f in bmx.faces:
        c = f.calc_center_median()
        if f[rl] == HELMET and (c - plane_co).dot(plane_no) < 0.008:
            f[rl] = VENT
    for f in bmx.faces:
        f.smooth = True
    bmx.verts.index_update()
    hb = BONES.index("head")
    add_bmesh(bmx, lambda f: f[rl], lambda v: [(hb, 1.0)])
    bmx.free()


helmet()

# ---------------------------------------------------------------- glasses and straps
def glasses():
    bmx = bmesh.new()
    rl = bmx.faces.layers.int.new("region")
    n_a, n_h = 24, 5
    grid = []
    for j in range(n_h):
        y = -0.026 + 0.042 * j / (n_h - 1)
        row = []
        for i in range(n_a + 1):
            a = math.radians(-78 + 156 * i / n_a)
            bulge = 1 - 0.25 * ((j / (n_h - 1)) - 0.5) ** 2
            r_x, r_z = 0.108 * bulge, 0.093 * bulge
            row.append(bmx.verts.new(hp(math.cos(a) * r_x - 0.004, y + 0.004, math.sin(a) * r_z)))
        grid.append(row)
    for j in range(n_h - 1):
        for i in range(n_a):
            f = bmx.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
            f[rl] = FRAME if j == n_h - 2 else LENS
    # thickness so it reads from any side
    ret = bmesh.ops.solidify(bmx, geom=bmx.faces[:], thickness=0.003)
    for f in bmx.faces:
        if f[rl] not in (LENS, FRAME):
            f[rl] = FRAME
    # temple arms back to the ears
    for s in (-1, 1):
        a = hp(0.02, 0.008, 0.091 * s)
        b = hp(-0.04, 0.0, 0.085 * s)
        cyl = bmesh.ops.create_cone(bmx, cap_ends=True, segments=6, radius1=0.0035, radius2=0.0035, depth=(b - a).length)
        d = (b - a).normalized()
        rot = Vector((0, 0, 1)).rotation_difference(d).to_matrix().to_4x4()
        for v in cyl["verts"]:
            v.co = (a + b) / 2 + (rot @ v.co)
        for f in {f for v in cyl["verts"] for f in v.link_faces}:
            f[rl] = FRAME
    # helmet straps under the chin
    for s in (-1, 1):
        a = hp(0.005, 0.02, 0.1 * s)
        b = hp(0.045, -0.095, 0.052 * s)
        cyl = bmesh.ops.create_cone(bmx, cap_ends=True, segments=5, radius1=0.0035, radius2=0.0035, depth=(b - a).length)
        d = (b - a).normalized()
        rot = Vector((0, 0, 1)).rotation_difference(d).to_matrix().to_4x4()
        for v in cyl["verts"]:
            v.co = (a + b) / 2 + (rot @ v.co)
        for f in {f for v in cyl["verts"] for f in v.link_faces}:
            f[rl] = STRAP
    for f in bmx.faces:
        f.smooth = True
    bmx.verts.index_update()
    hb = BONES.index("head")
    add_bmesh(bmx, lambda f: f[rl], lambda v: [(hb, 1.0)])
    bmx.free()


glasses()

# ---------------------------------------------------------------- write
print("total verts", len(verts_out), "tris", len(tris_out))
with open(OUT, "wb") as fh:
    fh.write(b"PRDR")
    fh.write(struct.pack("<I", 1))
    # bind joints: legs L,R (hip, knee, ankle, footPitch), arms L,R (shoulder, elbow, hand), spine (hip, shoulder)
    for s in (-1, 1):
        lg = LEGS[s]
        fh.write(struct.pack("<10f", *lg["hip"], *lg["knee"], *lg["ankle"], FOOT_PITCH))
    for s in (-1, 1):
        ar = ARMS[s]
        fh.write(struct.pack("<9f", *ar["shoulder"], *ar["elbow"], *ar["hand"]))
    fh.write(struct.pack("<6f", *HIP, *SHOULDER))
    fh.write(struct.pack("<II", len(verts_out), len(tris_out)))
    for (p, n, r, ws) in verts_out:
        ws = list(ws)[:4] + [(0, 0.0)] * (4 - len(ws))
        q = [int(round(w * 255)) for _, w in ws]
        q[0] += 255 - sum(q)
        fh.write(struct.pack("<6f", p.x, p.y, p.z, n.x, n.y, n.z))
        fh.write(struct.pack("<B4B4B3x", r, *[b for b, _ in ws], *q))
    for t in tris_out:
        fh.write(struct.pack("<3I", *t))
print("wrote", OUT)
