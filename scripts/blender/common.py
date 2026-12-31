"""Shared helpers for Pedly's Blender build scripts: tube sweeps, lathes, text and export."""

import bpy  # noqa: I001  (bpy first: it provides bmesh and mathutils)
import math
import random
import struct

import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree


class Part:
    """Triangles with a region per face; corner normals are smoothed up to `angle`."""

    def __init__(self):
        self.bm = bmesh.new()
        self.reg = self.bm.faces.layers.int.new("region")

    def add(self, build, region):
        """Runs `build(bm)` and tags the faces it made; closed pieces get outward normals."""
        before = set(self.bm.faces)
        build(self.bm)
        faces = [f for f in self.bm.faces if f not in before]
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        for f in faces:
            f[self.reg] = region
        return faces

    def add_open(self, build, region):
        before = set(self.bm.faces)
        build(self.bm)
        faces = [f for f in self.bm.faces if f not in before]
        for f in faces:
            f[self.reg] = region
        return faces


def catmull(pts, n):
    """Catmull-Rom through tuples of any length; n samples per span."""
    p = [Vector(q) if len(q) <= 4 else list(q) for q in pts]
    p = [list(q) for q in p]
    out = []
    for i in range(len(p) - 1):
        a, b, c, d = p[max(i - 1, 0)], p[i], p[i + 1], p[min(i + 2, len(p) - 1)]
        for k in range(n):
            t = k / n
            out.append([0.5 * (2 * b[j] + (c[j] - a[j]) * t + (2 * a[j] - 5 * b[j] + 4 * c[j] - d[j]) * t * t
                               + (3 * b[j] - a[j] - 3 * c[j] + d[j]) * t ** 3) for j in range(len(b))])
    out.append(p[-1])
    return out


def sweep(pts, sides=14, spans=4, power=2.0, lateral=Vector((0, 0, 1)), smooth=True):
    """Closed tube through (x, y, z, half_width, half_depth): width along `lateral`,
    depth in the plane of the path. power 2 = ellipse, higher = squarer."""
    rows = catmull(pts, spans) if smooth else [list(q) for q in pts]

    def build(bm):
        P = [Vector(r[:3]) for r in rows]
        lat = lateral.copy()
        loops = []
        for i, r in enumerate(rows):
            t = (P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]).normalized()
            lat = (lat - t * lat.dot(t)).normalized()
            dep = t.cross(lat).normalized()
            loop = []
            for k in range(sides):
                th = 2 * math.pi * k / sides
                c, s = math.cos(th), math.sin(th)
                e = 2 / power
                x = math.copysign(abs(c) ** e, c) * max(r[3], 1e-4)
                y = math.copysign(abs(s) ** e, s) * max(r[4], 1e-4)
                loop.append(bm.verts.new(P[i] + lat * x + dep * y))
            loops.append(loop)
        for a, b in zip(loops, loops[1:]):
            for k in range(sides):
                j = (k + 1) % sides
                bm.faces.new((a[k], a[j], b[j], b[k]))
        bm.faces.new(list(reversed(loops[0])))
        bm.faces.new(loops[-1])
    return build


def tube(a, b, r0, r1=None, sides=10):
    r1 = r0 if r1 is None else r1
    d = (Vector(b) - Vector(a)).normalized()
    lat = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
    return sweep([(*a, r0, r0), (*b, r1, r1)], sides=sides, spans=1, lateral=lat, smooth=False)


def ball(c, r, segments=14, rings=8):
    """Ellipsoid with half axes r = (x, y, z)."""
    def build(bm):
        res = bmesh.ops.create_uvsphere(bm, u_segments=segments, v_segments=rings, radius=1)
        for v in res["verts"]:
            v.co = Vector(c) + Vector((v.co.x * r[0], v.co.z * r[1], -v.co.y * r[2]))
    return build


def lathe(profile, segments=64, center=(0, 0, 0), closed=True):
    """Revolves (radius, z) points about the Z axis; `closed` joins the last point to the first."""
    c = Vector(center)

    def build(bm):
        rows = []
        for k in range(segments):
            a = 2 * math.pi * k / segments
            rows.append([bm.verts.new(c + Vector((math.cos(a) * r, math.sin(a) * r, z))) for r, z in profile])
        n = len(profile)
        for k in range(segments):
            a, b = rows[k], rows[(k + 1) % segments]
            for i in range(n if closed else n - 1):
                j = (i + 1) % n
                bm.faces.new((a[i], b[i], b[j], a[j]))
    return build


def text_mesh(body, size, bold=0.02, shear=0.25, max_edge=None):
    """(vertices, triangles) of flat text centred on the origin, in the XY plane facing +Z."""
    cu = bpy.data.curves.new("t", 'FONT')
    cu.body = body
    cu.size = size
    cu.offset = bold * size
    cu.shear = shear
    cu.resolution_u = 2
    cu.align_x = 'CENTER'
    cu.align_y = 'CENTER'
    ob = bpy.data.objects.new("t", cu)
    bpy.context.scene.collection.objects.link(ob)
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(ob)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=size * 0.004)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    if max_edge:
        for _ in range(4):
            long = [e for e in bm.edges if e.calc_length() > max_edge]
            if not long:
                break
            bmesh.ops.subdivide_edges(bm, edges=long, cuts=1)
            bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.normal_update()
    xs = [v.co.x for v in bm.verts]
    ys = [v.co.y for v in bm.verts]
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    bm.verts.index_update()
    vs = [Vector((v.co.x - cx, v.co.y - cy, 0)) for v in bm.verts]
    ts = [[v.index for v in (f.verts if f.normal.z > 0 else reversed(f.verts))] for f in bm.faces]
    bm.free()
    return vs, ts


def put_text(part, body, size, place, region, **kw):
    """Adds text with `place(x, y) -> Vector`; x runs along the text, y up."""
    vs, ts = text_mesh(body, size, **kw)

    def build(bm):
        nv = [bm.verts.new(place(v.x, v.y)) for v in vs]
        for t in ts:
            bm.faces.new([nv[i] for i in t])
    return part.add_open(build, region)


def ao_function(bms, distance, strength=0.75, rays=28, seed=3):
    """Ambient occlusion at (point, normal) against the given bmeshes."""
    trees = [BVHTree.FromBMesh(b) for b in bms]
    rnd = random.Random(seed)
    dirs = []
    while len(dirs) < rays:
        v = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1)))
        if 0.1 < v.length < 1:
            dirs.append(v.normalized())

    def ao(p, n):
        hit = tot = 0.0
        o = p + n * 0.0015
        for d in dirs:
            c = d.dot(n)
            if c < 0:
                d, c = -d, -c
            if c < 0.08:
                continue
            tot += c
            best = None
            for t in trees:
                loc, _, _, dist = t.ray_cast(o, d, distance)
                if loc is not None and (best is None or dist < best):
                    best = dist
            if best is not None:
                hit += c * (1 - best / distance) ** 0.5
        return 1 - strength * hit / max(tot, 1e-6)
    return ao


def corners(bm, region_of, angle=40):
    """Splits into (position, normal, region, source vertex) vertices plus triangles,
    smoothing normals only across edges flatter than `angle`."""
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.normal_update()
    bm.verts.index_update()
    lim = math.cos(math.radians(angle))
    index, verts, tris = {}, [], []
    for f in bm.faces:
        if f.calc_area() < 1e-11:
            continue
        r = region_of(f)
        ids = []
        for v in f.verts:
            n = Vector()
            for g in v.link_faces:
                if g.normal.dot(f.normal) > lim:
                    n += g.normal * g.calc_area()
            n = n.normalized() if n.length > 1e-12 else f.normal.copy()
            key = (v.index, r, round(n.x, 2), round(n.y, 2), round(n.z, 2))
            if key not in index:
                index[key] = len(verts)
                verts.append((v.co.copy(), n, r, v))
            ids.append(index[key])
        tris.append(ids)
    return verts, tris


def write_mesh(fh, verts, tris, ao):
    fh.write(struct.pack("<II", len(verts), len(tris)))
    for (p, n, r, _) in verts:
        fh.write(struct.pack("<6f2B2x", *p, *n, r, max(0, min(255, round(ao(p, n) * 255)))))
    for t in tris:
        fh.write(struct.pack("<3I", *t))
