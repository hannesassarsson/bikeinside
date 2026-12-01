#!/usr/bin/env python3
"""Converts Kenney Nature Kit OBJ models (CC0, www.kenney.nl) into the compact
binary that BikeinsideCore's ModelLibrary loads.

Usage: python3 scripts/convert_models.py "<path to Nature Kit>/Models/OBJ format" \
           BikeinsideCore/Sources/BikeinsideCore/Resources/models.bin

Format (little endian):
  "PMD2", u32 modelCount
  per model: u16 nameLen, name, u16 materialCount, (u16 len, name)*, u32 vertexCount,
             vertexCount * (3 f32 position, 3 f32 normal, u8 material index),
             u32 indexCount, indexCount * u16 (triangles, counter-clockwise).
Identical corners (position, normal, material) are merged.
"""
import math
import os
import struct
import sys

MODELS = [
    # conifers
    "tree_pineTallA", "tree_pineTallB", "tree_pineTallC", "tree_pineTallD",
    "tree_pineTallA_detailed", "tree_pineTallB_detailed", "tree_pineTallC_detailed", "tree_pineTallD_detailed",
    "tree_pineDefaultA", "tree_pineDefaultB", "tree_pineRoundA", "tree_pineRoundB", "tree_pineRoundC",
    "tree_pineRoundD", "tree_pineRoundE", "tree_pineRoundF", "tree_pineSmallA", "tree_pineSmallB",
    "tree_pineSmallC", "tree_pineSmallD", "tree_cone",
    # deciduous
    "tree_default", "tree_detailed", "tree_oak", "tree_fat", "tree_simple", "tree_small", "tree_tall",
    "tree_plateau", "tree_thin",
    # bushes and ground cover
    "plant_bush", "plant_bushDetailed", "plant_bushLarge", "plant_bushSmall", "plant_bushTriangle",
    "plant_bushLargeTriangle", "plant_flatShort", "plant_flatTall",
    "grass", "grass_large", "grass_leafs", "grass_leafsLarge",
    "flower_purpleA", "flower_purpleB", "flower_purpleC", "flower_redA", "flower_redB", "flower_redC",
    "flower_yellowA", "flower_yellowB", "flower_yellowC",
    "mushroom_red", "mushroom_redGroup", "mushroom_tan", "mushroom_tanGroup",
    # rocks
    "rock_largeA", "rock_largeB", "rock_largeC", "rock_largeD", "rock_largeE", "rock_largeF",
    "rock_tallA", "rock_tallB", "rock_tallC", "rock_tallD", "rock_tallE",
    "rock_smallA", "rock_smallB", "rock_smallC", "rock_smallD", "rock_smallE", "rock_smallF",
    "stone_largeA", "stone_largeB", "stone_largeC", "stone_largeD", "stone_largeE", "stone_largeF",
    "stone_tallA", "stone_tallB", "stone_tallC", "stone_smallA", "stone_smallB", "stone_smallC",
    # props
    "log", "log_large", "log_stack", "log_stackLarge", "stump_round", "stump_old", "stump_roundDetailed",
    "fence_simple", "fence_planks", "fence_gate", "sign", "campfire_logs", "tent_detailedClosed",
]


def load(path):
    vs, ns, tris = [], [], []
    mats, cur = [], 0
    for line in open(path, encoding="utf-8"):
        p = line.split()
        if not p:
            continue
        if p[0] == "v":
            vs.append(tuple(float(x) for x in p[1:4]))
        elif p[0] == "vn":
            ns.append(tuple(float(x) for x in p[1:4]))
        elif p[0] == "usemtl":
            name = p[1]
            if name not in mats:
                mats.append(name)
            cur = mats.index(name)
        elif p[0] == "f":
            corners = []
            for c in p[1:]:
                parts = c.split("/")
                vi = int(parts[0])
                ni = int(parts[2]) if len(parts) > 2 and parts[2] else None
                vi = vi - 1 if vi > 0 else len(vs) + vi
                if ni is not None:
                    ni = ni - 1 if ni > 0 else len(ns) + ni
                corners.append((vi, ni))
            for k in range(1, len(corners) - 1):  # fan
                tris.append((corners[0], corners[k], corners[k + 1], cur))
    if not mats:
        mats = ["_defaultMat"]
    out = []
    for a, b, c, m in tris:
        pa, pb, pc = vs[a[0]], vs[b[0]], vs[c[0]]
        u = [pb[i] - pa[i] for i in range(3)]
        w = [pc[i] - pa[i] for i in range(3)]
        fn = (u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0])
        l = math.sqrt(sum(x * x for x in fn)) or 1.0
        fn = tuple(x / l for x in fn)
        for (vi, ni) in (a, b, c):
            n = ns[ni] if ni is not None and ni < len(ns) else fn
            out.append((vs[vi], n, m))
    return mats, out


def main():
    src, dst = sys.argv[1], sys.argv[2]
    blob = bytearray(b"PMD2")
    blob += struct.pack("<I", len(MODELS))
    total = 0
    sizes = []
    for name in MODELS:
        mats, verts = load(os.path.join(src, name + ".obj"))
        nb = name.encode()
        blob += struct.pack("<H", len(nb)) + nb
        blob += struct.pack("<H", len(mats))
        for m in mats:
            mb = m.encode()
            blob += struct.pack("<H", len(mb)) + mb
        unique, index, lookup = [], [], {}
        for p, n, m in verts:
            key = (tuple(round(x, 5) for x in p), tuple(round(x, 3) for x in n), m)
            if key not in lookup:
                lookup[key] = len(unique)
                unique.append((p, n, m))
            index.append(lookup[key])
        blob += struct.pack("<I", len(unique))
        for p, n, m in unique:
            blob += struct.pack("<6fB", *p, *n, m)
        blob += struct.pack("<I", len(index))
        blob += struct.pack(f"<{len(index)}H", *index)
        total += len(unique)
        sizes.append(f"{name} {len(unique)}")
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(dst, "wb") as f:
        f.write(blob)
    print(" | ".join(sizes))
    print(f"{len(MODELS)} models, {total} vertices, {len(blob) // 1024} KB -> {dst}")


if __name__ == "__main__":
    main()
