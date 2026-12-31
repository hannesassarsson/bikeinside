"""Builds Pedly's road bike in Blender and writes bike.bin (frame, saddle, wheel, crank).

    python build_bike.py [output.bin]

An original aero road bike: airfoil tubes, one-piece cockpit with taped drops and
brake hoods, 45 mm rims, disc brakes. Bike frame: +X forward, +Y up, +Z right, metres.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *  # noqa: E402,F403

OUT = sys.argv[1] if len(sys.argv) > 1 else "bike.bin"
PAINT, ACCENT, CARBON, METAL, TYRE, PLASTIC, TAPE, SADDLE, LOGO, BOTTLE, CHAIN = range(11)
bpy.ops.wm.read_factory_settings(use_empty=True)

R = 0.34
REAR, FRONT = Vector((-0.5, R, 0)), Vector((0.52, R, 0))
BB = Vector((0, 0.29, 0))
SEAT = Vector((-0.158, 0.775, 0))     # seat cluster
HT, HB = Vector((0.398, 0.795, 0)), Vector((0.432, 0.692, 0))  # head tube
SADDLE_TOP = 1.0

# ------------------------------------------------------------------ frame
f = Part()
# down tube: deep airfoil, flared into the bottom bracket and the head tube
f.add(sweep([(0.012, 0.302, 0, .034, .040), (.06, .352, 0, .027, .038), (.22, .505, 0, .023, .036),
             (.36, .632, 0, .023, .034), (.425, .70, 0, .026, .036)], 18, 4, 2.5), PAINT)
f.add(sweep([(0, .285, 0, .036, .036), (-.03, .37, 0, .021, .031), (-.10, .585, 0, .015, .027),
             (-.15, .745, 0, .0145, .026), (-.166, .795, 0, .0145, .025)], 16, 4, 2.4), PAINT)
f.add(sweep([(-.15, .768, 0, .015, .020), (-.08, .777, 0, .0155, .018), (.16, .787, 0, .0165, .019),
             (.34, .786, 0, .021, .026), (.402, .778, 0, .024, .034)], 16, 4, 2.6), PAINT)
f.add(sweep([(*(HB + Vector((.004, -.008, 0))), .026, .031), (.416, .745, 0, .021, .030), (*HT, .0215, .028)], 18, 4, 2.2), PAINT)
f.add(lathe([(0.0, -.043), (.022, -.043), (.030, -.036), (.031, .036), (.022, .043), (0, .043)], 20, BB, closed=False), CARBON)
for s in (-1, 1):
    # chain stays, dropped seat stays, fork blades
    f.add(sweep([(-.015, .283, .022 * s, .012, .021), (-.10, .285, .036 * s, .010, .017), (-.28, .312, .052 * s, .009, .013),
                 (-.47, .337, .062 * s, .007, .014), (-.508, .341, .063 * s, .006, .016)], 12, 4, 2.4), PAINT)
    f.add(sweep([(-.112, .655, .008 * s, .008, .016), (-.17, .615, .028 * s, .007, .013), (-.33, .485, .05 * s, .006, .011),
                 (-.49, .352, .062 * s, .006, .011)], 12, 4, 2.4), PAINT)
    f.add(sweep([(.436, .700, .012 * s, .018, .029), (.450, .655, .035 * s, .012, .027), (.475, .54, .045 * s, .009, .022),
                 (.502, .41, .052 * s, .0075, .016), (.518, .342, .055 * s, .007, .013)], 14, 4, 2.4), ACCENT)
    f.add(tube((-.5, R, .060 * s), (-.5, R, .072 * s), .011, .009, 12), METAL)
    f.add(tube((.52, R, .050 * s), (.52, R, .064 * s), .011, .009, 12), METAL)
f.add(sweep([(.441, .70, -.03, .021, .012), (.441, .704, 0, .021, .016), (.441, .70, .03, .021, .012)], 12, 3, 2.4, Vector((1, 0, 0))), ACCENT)
f.add(sweep([(-.105, .662, -.012, .012, .010), (-.108, .662, .012, .012, .010)], 10, 1, 2.4, Vector((1, 0, 0)), False), PAINT)
# accent flash near the bottom bracket and on the head end of the down tube
f.add(sweep([(.075, .3665, 0, .0272, .0387), (.105, .395, 0, .0265, .0384)], 18, 2, 2.5), ACCENT)
f.add(sweep([(.115, .4045, 0, .0262, .0382), (.123, .412, 0, .0260, .0381)], 18, 1, 2.5), ACCENT)
f.add(sweep([(.335, .6095, 0, .0238, .0355), (.365, .637, 0, .0242, .0355)], 18, 2, 2.5), ACCENT)

# wordmark on both sides of the down tube
dt = (Vector((.36, .632, 0)) - Vector((.06, .352, 0))).normalized()
up = Vector((-dt.y, dt.x, 0))
mid = Vector((.262, .5435, 0))
for s in (-1, 1):
    def place(x, y, s=s):
        q = y / .036
        w = .0236 * max(0.0, 1 - abs(q) ** 2.5) ** (1 / 2.5)
        return mid + dt * (x * s) * 1.0 + up * y + Vector((0, 0, s * (w + .0012)))
    put_text(f, "PEDLY", .054, place, LOGO, bold=.03, shear=.2 * 1, max_edge=.02)

# cockpit: stem, bar tops, taped drops, hoods and levers
f.add(tube(tuple(HT), (.391, .815, 0), .0215, .0195, 16), CARBON)
f.add(sweep([(.388, .822, 0, .0185, .014), (.43, .834, 0, .016, .013), (.472, .845, 0, .02, .013)], 14, 3, 2.6), CARBON)
f.add(sweep([(.47, .846, -.175, .020, .0095), (.468, .848, -.08, .021, .0085), (.466, .847, 0, .018, .013),
             (.468, .848, .08, .021, .0085), (.47, .846, .175, .020, .0095)], 12, 4, 2.2, Vector((1, 0, 0))), CARBON)
for s in (-1, 1):
    z = .2 * s
    f.add(sweep([(.468, .847, .15 * s, .016, .0105), (.476, .846, .185 * s, .0145, .012), (.505, .843, z, .0145, .0135), (.545, .834, z, .0145, .0145),
                 (.583, .806, z, .0145, .0145), (.594, .765, z, .0145, .0145), (.577, .725, z * 1.02, .0145, .0145),
                 (.535, .702, z * 1.04, .0145, .0145), (.478, .698, z * 1.06, .0142, .0142)], 12, 4, 2.0, Vector((0, 1, 0))), TAPE)
    f.add(tube((.478, .698, z * 1.06), (.472, .698, z * 1.06), .0125, .011, 12), PLASTIC)
    f.add(sweep([(.522, .848, z, .0155, .011), (.548, .856, z, .0165, .018), (.582, .866, z, .0165, .021), (.606, .887, z, .0155, .021),
                 (.617, .908, z, .012, .012)], 14, 4, 2.4), PLASTIC)
    f.add(sweep([(.603, .876, z, .0085, .009), (.624, .853, z, .0105, .006), (.633, .81, z * 1.02, .0100, .0045),
                 (.628, .768, z * 1.05, .0085, .004), (.617, .742, z * 1.07, .006, .0035)], 10, 4, 2.6), METAL)
    # calipers
    c = Vector((-.445, .372, -.046)) if s < 0 else Vector((.478, .392, -.046))
    f.add(sweep([(c.x - .022, c.y, c.z, .013, .015), (c.x + .022, c.y + .004, c.z, .013, .014)], 10, 1, 4, smooth=False), PLASTIC)
# small bike computer on an out-front mount
f.add(sweep([(.47, .852, 0, .008, .004), (.52, .868, 0, .008, .004)], 8, 1, 3, smooth=False), PLASTIC)
f.add(sweep([(.505, .8765, 0, .026, .008), (.592, .8765, 0, .026, .008)], 16, 1, 6, smooth=False), PLASTIC)

# drivetrain that does not turn: cassette, derailleur, chain
for k in range(9):
    r = .022 + .0036 * k
    z = .053 - .0040 * k
    f.add(lathe([(.012, z - .001), (r, z - .0009), (r, z + .0009), (.012, z + .001)], 28, REAR), METAL)
CZ, KZ = .052, .040
f.add(sweep([(0, .29 + .1015, CZ, .0032, .0042), (-.5, R + .038, KZ, .0032, .0042)], 6, 1, 5, smooth=False), CHAIN)
f.add(sweep([(-.012, .29 - .1010, CZ, .0032, .0042), (-.25, .222, .046, .0032, .0042), (-.468, .213, KZ, .0032, .0042)], 6, 3, 5), CHAIN)
f.add(sweep([(-.468, .213, KZ, .0032, .0042), (-.476, .235, KZ, .0032, .0042), (-.468, .27, KZ, .0032, .0042), (-.47, .30, KZ, .0032, .0042)], 6, 3, 5), CHAIN)
for y in (.224, .283):
    f.add(lathe([(.003, KZ - .003), (.0125, KZ - .002), (.0125, KZ + .002), (.003, KZ + .003)], 14, (-.478, y, 0)), PLASTIC)
f.add(sweep([(-.476, .222, KZ + .007, .0018, .011), (-.480, .286, KZ + .007, .0018, .012)], 8, 1, 4, smooth=False), CARBON)
f.add(sweep([(-.482, .288, .058, .010, .014), (-.500, .312, .068, .008, .012), (-.505, .335, .068, .006, .010)], 10, 3, 2.6), PLASTIC)

# bottles in cages
for (a, d, l) in ((Vector((.052, .404, 0)) + up * .030, dt, .135), (Vector((-.022, .475, 0)), Vector((-.28, .96, 0)).normalized(), .135)):
    e = a + d * l
    f.add(sweep([(*a, .033, .033), (*(a + d * .01), .0365, .0365), (*(a + d * (l * .62)), .0365, .0365), (*(a + d * (l * .68)), .0325, .0325),
                 (*(a + d * (l * .74)), .0365, .0365), (*(a + d * (l * .94)), .036, .036), (*e, .028, .028)], 16, 2), BOTTLE)
    f.add(sweep([(*e, .029, .029), (*(e + d * .012), .027, .027), (*(e + d * .016), .012, .012), (*(e + d * .032), .010, .010)], 14, 1, smooth=False), PLASTIC)
    f.add(sweep([(*(a + d * .018), .0378, .0378), (*(a + d * .030), .0378, .0378)], 16, 1, smooth=False), CARBON)
    f.add(sweep([(*(a + d * .085), .0378, .0378), (*(a + d * .094), .0378, .0378)], 16, 1, smooth=False), CARBON)

# ------------------------------------------------------------------ saddle and post (moves with rider height)
sd = Part()
y = SADDLE_TOP
sd.add(sweep([(-.148, .70, 0, .0118, .020), (-.166, .79, 0, .0118, .020), (-.19, y - .045, 0, .0115, .019)], 14, 3, 2.3), CARBON)
sd.add(sweep([(-.225, y - .042, 0, .016, .008), (-.155, y - .042, 0, .016, .008)], 10, 1, 4, smooth=False), METAL)
for s in (-1, 1):
    sd.add(sweep([(-.30, y - .026, .022 * s, .0035, .0035), (-.24, y - .042, .021 * s, .0035, .0035), (-.13, y - .042, .021 * s, .0035, .0035),
                  (-.05, y - .024, .010 * s, .0035, .0035)], 6, 3), METAL)
sd.add(sweep([(-.318, y - .002, 0, .050, .007), (-.30, y - .004, 0, .070, .013), (-.25, y - .008, 0, .072, .0145), (-.19, y - .012, 0, .050, .0145),
              (-.13, y - .012, 0, .027, .0125), (-.06, y - .012, 0, .020, .011), (-.03, y - .016, 0, .013, .007)], 18, 4, 2.3), SADDLE)

# ------------------------------------------------------------------ wheel
w = Part()
tyre = [(R - .013 + .013 * math.cos(a), .0135 * math.sin(a)) for a in [math.radians(d) for d in range(-125, 126, 25)]]
w.add(lathe(tyre, 72), TYRE)
rim = [(R - .0205, .0125), (R - .034, .0140), (R - .052, .0125), (R - .066, .0065), (R - .068, 0),
       (R - .066, -.0065), (R - .052, -.0125), (R - .034, -.0140), (R - .0205, -.0125)]
w.add(lathe(rim, 72), CARBON)
for s in (-1, 1):
    for c in (90, 210, 330):
        def arc(x, yy, s=s, c=c):
            r = R - .0435 + yy
            a = math.radians(c) - s * x / r
            d = abs(yy + .0)
            return Vector((math.cos(a) * r, math.sin(a) * r, s * (.0142 - max(0, -yy - .001) * .10 + .0006)))
        put_text(w, "PEDLY", .026, arc, LOGO, bold=.03, shear=.2, max_edge=.02)
for k in range(24):
    a = 2 * math.pi * k / 24
    s = 1 if k % 2 else -1
    b = a + (.33 if (k // 2) % 2 else -.33)
    w.add(sweep([(math.cos(b) * .021, math.sin(b) * .021, .026 * s, .0012, .0016), (math.cos(a) * (R - .066), math.sin(a) * (R - .066), .002 * s, .0008, .0017)],
                4, 1, smooth=False), METAL)
w.add(lathe([(.006, -.046), (.013, -.046), (.0135, -.034), (.0235, -.031), (.0235, -.024), (.0125, -.018), (.0125, .018), (.0235, .024), (.0235, .031),
             (.0135, .034), (.013, .046), (.006, .046)], 20), PLASTIC)
# disc rotor on the left
zr = -.040
w.add(lathe([(.058, zr - .0009), (.070, zr - .0009), (.070, zr + .0009), (.058, zr + .0009)], 40), METAL)
for k in range(6):
    a = 2 * math.pi * k / 6
    w.add(sweep([(math.cos(a) * .015, math.sin(a) * .015, zr, .001, .006), (math.cos(a + .35) * .038, math.sin(a + .35) * .038, zr, .001, .0032),
                 (math.cos(a + .5) * .060, math.sin(a + .5) * .060, zr, .001, .0035)], 6, 2, 4), METAL)

# ------------------------------------------------------------------ crank (turns about Z at the bottom bracket)
c = Part()


def ring(r0, r1, z, teeth):
    def build(bm):
        n = teeth * 2
        rows = []
        for k in range(n):
            a = 2 * math.pi * k / n
            t = .0032 if k % 2 == 0 else -.0008
            rows.append([bm.verts.new(Vector((math.cos(a) * r, math.sin(a) * r, zz))) for r, zz in
                         ((r0, z - .0014), (r1 + t, z - .0008), (r1 + t, z + .0008), (r0, z + .0014))])
        for k in range(n):
            a, b = rows[k], rows[(k + 1) % n]
            for i in range(4):
                bm.faces.new((a[i], b[i], b[(i + 1) % 4], a[(i + 1) % 4]))
    return build


c.add(ring(.077, .1015, CZ, 50), CARBON)
c.add(ring(.062, .074, CZ - .008, 34), METAL)
for k in range(4):
    a = math.radians(45 + 90 * k)
    c.add(sweep([(math.cos(a) * .012, math.sin(a) * .012, CZ + .008, .005, .013), (math.cos(a) * .055, math.sin(a) * .055, CZ + .004, .004, .010),
                 (math.cos(a) * .085, math.sin(a) * .085, CZ, .003, .007)], 10, 3, 3), CARBON)
for s in (-1, 1):
    z = .066 * s
    c.add(sweep([(-.014 * s, 0, z, .007, .013), (0, 0, z, .009, .0175), (.05 * s, 0, z + .003 * s, .0085, .0145), (.13 * s, 0, z + .008 * s, .0075, .012),
                 (.17 * s, 0, z + .009 * s, .0075, .0125), (.181 * s, 0, z + .009 * s, .006, .008)], 12, 3, 2.8), CARBON)
    c.add(tube((0, 0, z + .006 * s), (0, 0, z + .0115 * s), .011, .0095, 14), METAL)
    c.add(tube((.17 * s, 0, z + .012 * s), (.17 * s, 0, z + .05 * s), .0055, .005, 8), METAL)

# ------------------------------------------------------------------ write
with open(OUT, "wb") as fh:
    fh.write(b"PBIK" + struct.pack("<II", 1, 4))
    total = 0
    for part, others, dist in ((f, [sd], .12), (sd, [f], .10), (w, [], .035), (c, [], .05)):
        vs, ts = corners(part.bm, lambda q, p=part: q[p.reg])
        write_mesh(fh, vs, ts, ao_function([part.bm] + [o.bm for o in others], dist))
        total += len(ts)
        print("part", len(vs), len(ts))
print("wrote", OUT, "tris", total)
