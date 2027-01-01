#!/usr/bin/env python3
"""Turns saved map data into a real place for Pedly: heights, shoreline, greenery,
buildings and roller-coaster tracks in one small file, and the road as text.

    python3 -I scripts/make_place.py <place> <folder with saved map data> <output .bin> [preview.png]

The folder holds Overpass results (dj*.json, os*.json) from OpenStreetMap (© OpenStreetMap
contributors, ODbL) and Terrarium height tiles (h<x>_<y>.png; EU-DEM, produced
using Copernicus data and information funded by the European Union). Fetched once; the
app never talks to a map service. x is metres east and z metres south of the
place's center.
"""
import json, math, struct, sys, heapq, collections, re
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

PLACES = {
    'djurgarden': dict(
        files='dj', center=(59.3265, 18.13), box=(-3100, -1750, 2250, 1400), zoom=14, step=10, rural=False,
        cost={'footway': 1.25, 'path': 1.2, 'track': 1.05, 'service': 1.2, 'pedestrian': 1.3},
        via=[(59.33160, 18.09362), (59.32808, 18.09659), (59.32424, 18.0990), (59.32320, 18.1104), (59.32399, 18.11705), (59.32282, 18.12528),
             (59.32329, 18.1351), (59.32329, 18.1446), (59.32079, 18.15252), (59.32177, 18.15473), (59.32269, 18.15347), (59.32985, 18.13206),
             (59.33050, 18.1325), (59.33283, 18.12813), (59.33366, 18.12547), (59.33312, 18.12148), (59.33366, 18.11262), (59.33334, 18.10407), (59.33255, 18.09837)],
        start=44,  # 220 m earlier, so the ride begins by rolling over the bridge
        seeds=[(59.319794, 18.12889), (59.3303, 18.105), (59.3215, 18.09)],
        sea=(range(-1000, -300, 40), range(-500, -420, 20)),  # the still water of Djurgårdsbrunnsviken
        own={'Nordiska museet', 'Vasamuseet', 'Eclipse', 'torn', 'Fritt fall', 'Katapulten', 'Bredablick', 'Kaknästornet', 'Jetline', 'Sollidenscenen'},
        special={'Rosendals slott': 20, 'Thielska galleriet': 21, 'Prins Eugens Waldemarsudde': 22, 'Liljevalchs konsthall': 23, 'Cirkus': 24, 'Biologiska museet': 25,
                 'Hasselbacken': 26, 'Etnografiska museet': 27, 'Sjöhistoriska museet': 28, 'Djurgårdsbrunns värdshus': 22, 'Abbamuseet': 29, 'Alkärrshallen': 23}),
    # Simrishamn - Brantevik - Skillinge - Glimmingehus - Bolshög - Gislöv - Östra Nöbbelöv - Simris
    # (the box covers the whole map on the route card, not only the land near the road)
    'osterlen': dict(
        files='os', center=(55.515, 14.285), box=(-12300, -6460, 12960, 6300), zoom=13, step=20, rural=True,
        cost={'service': 1.5, 'track': 1.9, 'cycleway': 1.15, 'pedestrian': 1.3, 'primary': 1.3},
        via=[(55.557049, 14.353463), (55.554476, 14.357179), (55.546014, 14.355955), (55.539982, 14.355828), (55.515675, 14.346315), (55.510685, 14.335858),
             (55.490489, 14.309036), (55.474819, 14.284294), (55.477065, 14.279839), (55.487119, 14.265871), (55.493533, 14.251742), (55.499405, 14.230453),
             (55.502405, 14.223478), (55.511667, 14.232549), (55.511493, 14.255733), (55.516003, 14.286696), (55.508797, 14.296306), (55.516396, 14.301222),
             (55.53483, 14.320593), (55.542549, 14.332031), (55.547382, 14.343528), (55.553224, 14.348132)],
        start=0, seeds=[(55.515, 14.366)],
        sea=None,  # the data has the sea bed here, so the lowest beaches tell
        own={'Glimmingehus', 'Simris kyrka', 'Östra Nöbbelövs kyrka', 'Bolshögs kyrka', 'Sankt Nicolai kyrka'}, special={}),
    # Ystad - Nybrostrand - Hammar - Ales stenar - Kåseberga - Valleberga - Ingelstorp - Köpingebro
    'ystad': dict(
        files='ys', center=(55.42, 13.945), box=(-11400, -6000, 11500, 6000), zoom=13, step=20, rural=True, corner=3, tightest=34,
        cost={'service': 1.5, 'track': 1.9, 'cycleway': 1.15, 'pedestrian': 1.3, 'primary': 1.3},
        via=[(55.429406, 13.820571), (55.427566, 13.823574), (55.430363, 13.847673), (55.4354, 13.87792), (55.436445, 13.898527), (55.432563, 13.945199),
             (55.407952, 14.019183), (55.38928, 14.054661), (55.384821, 14.055377), (55.383769, 14.053054), (55.382495, 14.055446), (55.385199, 14.062321),
             (55.38575, 14.065233), (55.389712, 14.062493), (55.417207, 14.067818), (55.427342, 14.06292), (55.435493, 14.033309), (55.452748, 13.935227),
             (55.439371, 13.870447), (55.43421, 13.827254)],
        start=0, seeds=[(55.39, 13.95)], sea=None,
        own={'Sankta Maria kyrka', 'Valleberga kyrka', 'Ingelstorps kyrka'}, special={'Klosterkyrkan': 39}),
}
PLACE, SRC, OUT = PLACES[sys.argv[1]], sys.argv[2], sys.argv[3]
RURAL, F = PLACE['rural'], PLACE['files']
LAT0, LON0 = PLACE['center']
KX, KZ = 111320 * math.cos(math.radians(LAT0)), 111400
X0, Z0, X1, Z1 = PLACE['box']
P = lambda g: ((g['lon'] - LON0) * KX, -(g['lat'] - LAT0) * KZ)
load = lambda f: json.load(open(f'{SRC}/{f}'))['elements']
def rings(e):
    if e.get('geometry'): yield [P(g) for g in e['geometry']], True
    # relations: join the member ways into closed rings
    for role in ('outer', 'inner'):
        parts = [[P(g) for g in m['geometry']] for m in e.get('members', []) if m.get('role') == role and m.get('geometry')]
        while parts:
            r = parts.pop()
            grown = True
            while grown and math.dist(r[0], r[-1]) > 0.5:
                grown = False
                for i, q in enumerate(parts):
                    if math.dist(q[0], r[-1]) < 0.5: r += parts.pop(i)[1:]; grown = True; break
                    if math.dist(q[-1], r[-1]) < 0.5: r += parts.pop(i)[::-1][1:]; grown = True; break
            yield r, role == 'outer'

# ---- the road: shortest way through the real streets and paths past these places
roads = load(F + '-roads.json') + [e for e in load(F + '.json') if 'highway' in e['tags']]
graph, xy, seen = collections.defaultdict(dict), {}, set()
COST, VIA = PLACE['cost'], PLACE['via']
for w in roads:
    if w['id'] in seen or w['tags'].get('tunnel') or RURAL and w['tags'].get('access') == 'private': continue
    seen.add(w['id'])
    q = [(round(g['lat'], 7), round(g['lon'], 7)) for g in w['geometry']]
    for n in q: xy[n] = P(dict(lat=n[0], lon=n[1]))
    for a, b in zip(q, q[1:]):
        c = math.dist(xy[a], xy[b]) * COST.get(w['tags']['highway'], 1)
        for u, v in ((a, b), (b, a)): graph[u][v] = min(c, graph[u].get(v, 1e9))
nodes = [min(xy, key=lambda n: math.dist(xy[n], P(dict(lat=a, lon=b)))) for a, b in VIA]
path, used = [], set()
for a, b in zip(nodes, nodes[1:] + nodes[:1]):
    D, prev, h = {a: 0}, {}, [(0, a)]
    while h:
        d, u = heapq.heappop(h)
        if u == b: break
        for v, c in graph[u].items():
            e = d + c * (8 if v in used and v != b else 1)
            if e < D.get(v, 1e18): D[v] = e; prev[v] = u; heapq.heappush(h, (e, v))
    leg = [b]
    while leg[-1] != a: leg.append(prev[leg[-1]])
    path += leg[::-1][:-1]; used |= set(leg)
def resample(p, step):
    p = np.array(p + [p[0]]) if not isinstance(p, np.ndarray) else np.vstack([p, p[:1]])
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
    t = np.linspace(0, s[-1], int(round(s[-1] / step)), endpoint=False)
    return np.c_[np.interp(t, s, p[:, 0]), np.interp(t, s, p[:, 1])], s[-1]
def smooth(a, sigma):
    k = np.exp(-0.5 * (np.arange(-60, 61) / sigma) ** 2); k /= k.sum()
    return np.stack([np.convolve(np.r_[c[-60:], c, c[:60]], k, 'valid') for c in a.T], 1)
line, _ = resample([xy[n] for n in path], 5)
line = smooth(line, 3.0)
def turning(p):  # curvature (1/m) over 20 m
    h = np.roll(p, -1, 0) - p; a = np.arctan2(h[:, 1], h[:, 0])
    return np.abs(np.angle(np.exp(1j * (np.roll(a, -2) - np.roll(a, 2))))) / 20
line, length = resample(line, 5)
TIGHTEST = PLACE.get('tightest', 30)
for _ in range(400):  # round off only the corners that are too tight for a road
    turn = turning(line)
    if turn.max() < 1 / TIGHTEST: break
    w = smooth((turn > 1 / (TIGHTEST + 2)).astype(float)[:, None], 4); w = np.minimum(w / w.max(), 1)
    line = line * (1 - w) + smooth(line, 2) * w
    line, length = resample(line, 5)
line = np.roll(line, PLACE['start'], 0)
turn = turning(line)
print('road', round(length), 'm, tightest radius', round(1 / turn.max()), 'm at', np.round(line[turn.argmax()]))

# ---- water: draw the shores, pour water in the middle
S = 5; W, H = (X1 - X0) // S, (Z1 - Z0) // S
px = lambda p: ((p[0] - X0) / S, (p[1] - Z0) / S)
shore = Image.new('L', (W, H), 0); d = ImageDraw.Draw(shore)
natural = [e for e in load(F + '.json') if 'natural' in e['tags']]
for e in natural:
    if e['tags']['natural'] == 'coastline': d.line([px(p) for p in next(rings(e))[0]], fill=1)
for lat, lon in PLACE['seeds']:
    x, z = px(P(dict(lat=lat, lon=lon)))
    if shore.getpixel((int(x), int(z))) == 0: ImageDraw.floodfill(shore, (int(x), int(z)), 1)
for e in natural:
    if e['tags']['natural'] == 'water' and not RURAL:  # ponds up in the fields would be dug down to the level of the sea
        for r, outer in rings(e):
            if len(r) > 2: d.polygon([px(p) for p in r], fill=1 if outer else 0)
water = np.array(shore) > 0
def distance(mask):  # metres to the nearest True cell (jump flooding)
    yy, xx = np.mgrid[0:H, 0:W]; best = np.where(mask, 0, 1e9).astype(float); ny, nx = yy.copy(), xx.copy()
    for s in (64, 32, 16, 8, 4, 2, 1, 1):
        for dy in (-s, 0, s):
            for dx in (-s, 0, s):
                sy, sx = np.clip(yy + dy, 0, H - 1), np.clip(xx + dx, 0, W - 1)
                cy, cx, ok = ny[sy, sx], nx[sy, sx], best[sy, sx] < 1e9
                q = np.where(ok, (cy - yy) ** 2 + (cx - xx) ** 2, 1e9); b = q < best
                best[b], ny[b], nx[b] = q[b], cy[b], cx[b]
    return np.sqrt(best) * S
toShore = np.where(water, -distance(~water), distance(water))

# ---- heights
tiles = {tuple(map(int, re.findall(r'\d+', f.name))): np.array(Image.open(f).convert('RGB')).astype(float) for f in __import__('pathlib').Path(SRC).glob('h*_*.png')}
def height(x, z):
    n = 2 ** PLACE['zoom']; lat, lon = LAT0 - z / KZ, LON0 + x / KX
    tx, ty = (lon + 180) / 360 * n, (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n
    t = tiles.get((int(tx), int(ty)))
    if t is None: return 0
    r, g, b = t[int(ty % 1 * 256), int(tx % 1 * 256)]
    return r * 256 + g + b / 256 - 32768
C = PLACE['step']; CW, CH = (X1 - X0) // C, (Z1 - Z0) // C
raw = np.array([[max(0, height(X0 + c * C, Z0 + r * C)) for c in range(CW)] for r in range(CH)])
near = toShore[::C // S, ::C // S][:CH, :CW]
# The data's level in still water is what the sea should be. Other water
# has blocky artefacts, so only land counts, and it slopes down to the shore of the map.
sea = np.percentile(raw[(near > 5) & (near < 30)], 10) - 0.7 if PLACE['sea'] is None else np.median([height(x, z) for x in PLACE['sea'][0] for z in PLACE['sea'][1] if toShore[(z - Z0) // S, (x - X0) // S] < -15])
print('height data has the sea at', round(sea, 1))
land = (near > 12).astype(float)
def blur(a, s):
    k = np.exp(-0.5 * (np.arange(-12, 13) / s) ** 2); k /= k.sum()
    a = np.apply_along_axis(lambda v: np.convolve(np.pad(v, 12, 'edge'), k, 'valid'), 0, a)
    return np.apply_along_axis(lambda v: np.convolve(np.pad(v, 12, 'edge'), k, 'valid'), 1, a)
heights = blur(np.clip(raw - sea, 0, 120 if RURAL else 60) * land, 25 / C) / np.maximum(blur(land, 25 / C), 1e-3)
heights = np.where(near > 0, np.minimum(heights, 1.2 + near * 0.16), 0)
def at(a, x, z, s): return a[min(max(int(round((z - Z0) / s)), 0), a.shape[0] - 1), min(max(int(round((x - X0) / s)), 0), a.shape[1] - 1)]

# ---- greenery: 0 house, 40 street or yard, 110 garden, 150 lawn, 200-205 crops, 255 wood
buildings = load(F + '-build.json')
houses = Image.new('L', (W, H), 0); d = ImageDraw.Draw(houses)
for e in buildings:
    for r, outer in rings(e):
        if len(r) > 2: d.polygon([px(p) for p in r], fill=255 if outer else 0)
town = np.array(houses.filter(ImageFilter.GaussianBlur(12))) / 255.0
green = Image.fromarray(np.full((H, W), 150, np.uint8) if RURAL else np.where(town > 0.2, 40, 110).astype(np.uint8)); d = ImageDraw.Draw(green)
def crops(r, seed):  # a field on the map is often several: split it along its longest side, a strip of grass between
    (ax, az), (bx, bz) = max(zip(r, r[1:] + r[:1]), key=lambda s: math.dist(*s))
    L = math.dist((ax, az), (bx, bz)) or 1; ux, uz = (bx - ax) / L, (bz - az) / L
    q = np.array([px(p) for p in r]); x0, z0 = np.maximum(np.floor(q.min(0)).astype(int), 0); x1, z1 = np.minimum(np.ceil(q.max(0)).astype(int) + 1, (W, H))
    if x1 <= x0 or z1 <= z0: return
    m = Image.new('1', (int(x1 - x0), int(z1 - z0))); ImageDraw.Draw(m).polygon([tuple(p) for p in q - (x0, z0)], fill=1)
    yy, xx = np.mgrid[z0:z1, x0:x1]; x, z = X0 + (xx + 0.5) * S - ax, Z0 + (yy + 0.5) * S - az
    u, v = (x * ux + z * uz) / 340, (z * ux - x * uz) / 230; fu, fv = np.floor(u).astype(int), np.floor(v).astype(int)
    kind = ((fu * 92821 ^ fv * 68917) + seed) * 2654435761 % 2 ** 32 // 65536 % 6 + 200
    edge = (np.abs(u - np.round(u)) * 340 < 4) | (np.abs(v - np.round(v)) * 230 < 4)
    green.paste(Image.fromarray(np.where(edge, 150, kind).astype(np.uint8)), (int(x0), int(z0)), m)
if RURAL:
    land = load(F + '-land.json'); use = lambda e: e['tags'].get('landuse') or e['tags'].get('leisure')
    layers = [(e, 200) for e in land if use(e) == 'farmland'] + [(e, 110) for e in land if use(e) in ('residential', 'farmyard', 'orchard', 'allotments', 'cemetery', 'garden', 'village_green')] \
        + [(e, 40) for e in land if use(e) == 'industrial'] + [(e, 150) for e in land if use(e) in ('grass', 'meadow', 'pitch', 'park', 'recreation_ground', 'vineyard', 'playground')] \
        + [(e, {'wood': 255, 'scrub': 110, 'grassland': 150, 'wetland': 150, 'beach': 150, 'bare_rock': 150}.get(e['tags']['natural'])) for e in natural] + [(e, 255) for e in land if use(e) == 'forest']
else:
    layers = [(e, v) for f, v in (('-grass.json', 150), ('-wood.json', 255)) for e in load(F + f)]
for e, v in layers:
    if v is None: continue
    for r, outer in rings(e):
        if len(r) > 2 and outer:
            if v == 200: crops(r, e['id'])
            else: d.polygon([px(p) for p in r], fill=v)
if RURAL:
    for e in natural:
        if e['tags']['natural'] == 'tree_row': d.line([px(p) for p in next(rings(e))[0]], fill=255, width=2)
    green = Image.fromarray(np.where((town > 0.3) & (np.array(green) == 110), 40, np.array(green)).astype(np.uint8)); d = ImageDraw.Draw(green)
for w in roads:
    t = w['tags']['highway']
    if t not in ('footway', 'path', 'track', 'cycleway'): d.line([px(P(g)) for g in w['geometry']], fill=40, width=1 if RURAL and t in ('service', 'track', 'unclassified') else 2)
grown = np.array(houses.filter(ImageFilter.MaxFilter(3)))
green = np.where(grown > 0, 0, np.array(green)).astype(np.uint8)

# ---- buildings
OWN, SPECIAL = PLACE['own'], PLACE['special']
named = {e['tags']['name']: P(e.get('center') or e) for e in load(F + '-named.json') if 'tourism' in e['tags'] and 'name' in e['tags']}
def simplify(r, eps):
    if len(r) < 3: return r
    a, b = np.array(r[0]), np.array(r[-1]); ab = b - a; L = math.hypot(*ab) or 1e-9
    ds = [abs(ab[0] * (p[1] - a[1]) - ab[1] * (p[0] - a[0])) / L for p in r[1:-1]]
    i = int(np.argmax(ds))
    return simplify(r[:i + 2], eps)[:-1] + simplify(r[i + 1:], eps) if ds[i] > eps else [r[0], r[-1]]
inside = lambda p, r: sum((a[1] > p[1]) != (b[1] > p[1]) and p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0] for a, b in zip(r, r[1:] + r[:1])) % 2 == 1
def box(r):  # the smallest rectangle around an outline, clockwise
    best = None
    for a, b in zip(r, r[1:] + r[:1]):
        L = math.dist(a, b)
        if L < 1: continue
        ux, uz = (b[0] - a[0]) / L, (b[1] - a[1]) / L; u = [p[0] * ux + p[1] * uz for p in r]; v = [p[1] * ux - p[0] * uz for p in r]
        size = (max(u) - min(u)) * (max(v) - min(v))
        if best is None or size < best[0]: best = size, [(q * ux - w * uz, q * uz + w * ux) for q, w in ((min(u), min(v)), (max(u), min(v)), (max(u), max(v)), (min(u), max(v)))]
    return best
SPACE = 5.6 if RURAL else 7.5  # from the middle of the road to the nearest wall
blob, count, dropped, kinds = b'', 0, [], collections.Counter()
moved, CORNER = [], PLACE.get('corner', 5) if RURAL else 10
for e in buildings:
    t = e['tags']; name = t.get('name', '')
    if t.get('building') in ('roof', 'ruins', 'houseboat', 'no') or t.get('layer', '0').startswith('-') or t.get('location') == 'underground': continue
    for r, outer in rings(e):
        if not outer or len(r) < 4: continue
        r = r[:-1] if math.dist(r[0], r[-1]) < 0.5 else r
        k = max(range(len(r)), key=lambda i: math.dist(r[i], r[0]))
        r = simplify(r[:k + 1], 0.6)[:-1] + simplify(r[k:] + r[:1], 0.6)[:-1]
        if len(r) < 3 or len(r) > 250: continue
        area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(r, r[1:] + r[:1])) / 2
        if area < 0: r = r[::-1]; area = -area     # x east, z south: this is clockwise seen from above
        cx, cz = np.mean(r, 0)
        if not (X0 + 60 < min(p[0] for p in r) and max(p[0] for p in r) < X1 - 60 and Z0 + 60 < min(p[1] for p in r) and max(p[1] for p in r) < Z1 - 60) or area < 12: continue
        if name in OWN: print('own', name, np.round([cx, cz]), 'size', np.round(np.ptp(r, 0)), 'axis', round(math.degrees(math.atan2(*(np.array(max(zip(r, r[1:] + r[:1]), key=lambda s: math.dist(*s))[1]) - max(zip(r, r[1:] + r[:1]), key=lambda s: math.dist(*s))[0])[::-1])))); continue
        if inside(named.get('Kaknästornet', (9e9, 0)), r) and area < 3000: print('own (tower)', name, np.round([cx, cz])); continue
        if RURAL:
            if t.get('man_made') == 'windmill' or t.get('building') == 'slurry_tank': continue
            size, rect = box(r)
            if area > 0.72 * size: r = rect  # a plain gabled house
        dense = [(a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u) for a, b in zip(r, r[1:] + r[:1]) for u in np.linspace(0, 1, max(2, int(math.dist(a, b) / 3)), endpoint=False)]
        gap = np.hypot(*(line - (cx, cz)).T).min()
        if gap < 400: gap = min(np.hypot(*(line - p).T).min() for p in dense)
        if RURAL:
            if gap > 900 and (area < 500 or gap > 2200): continue
            for _ in range(8):  # streets are narrower than our road: houses take a small step back
                if gap >= SPACE: break
                p = min(dense, key=lambda p: np.hypot(*(line - p).T).min()); q = line[np.hypot(*(line - p).T).argmin()]
                off = np.array([cx, cz]) - line[np.hypot(*(line - (cx, cz)).T).argmin()]; off = off / (math.hypot(*off) or 1) * (SPACE - gap + 0.1)
                r, dense = [(x + off[0], z + off[1]) for x, z in r], [(x + off[0], z + off[1]) for x, z in dense]; cx, cz = cx + off[0], cz + off[1]
                moved.append(math.hypot(*off)); gap = min(np.hypot(*(line - p).T).min() for p in dense)
        if gap < SPACE: dropped.append((name, round(float(gap), 1), round(area))); continue
        if at(toShore, cx, cz, S) < -4 and area < 150: continue
        inTown = not RURAL and at(town, cx, cz, S) > 0.2 and (cz < -560 and cx < -900 or cx < -2300 or cz > 900)
        try: hgt = float(re.match(r'[\d.]+', t.get('height', '')).group())
        except AttributeError:
            try: hgt = float(t['building:levels']) * 3.3 + 0.8
            except (KeyError, ValueError): hgt = (2.5 if area < 40 else 3.1 if area < 140 else 3.6 if area < 320 or at(town, cx, cz, S) < 0.25 else 5 if area < 900 else 7) if RURAL else 19 if inTown and area > 180 else 3 if area < 40 else 4.6 if area < 130 else 7 if area < 500 else 10
        roll = (int(e['id']) * 2654435761 >> 8) % 100
        cls = SPECIAL.get(name) or next((SPECIAL[n] for n, p in named.items() if n in SPECIAL and inside(p, r)), None)
        if cls is None:
            fair = -2070 < cx < -1780 and 290 < cz < 470
            village = RURAL and at(town, cx, cz, S) > 0.12
            if RURAL and area > 900 and village: cls = 38
            elif RURAL and not village and area > 220: cls = 37 if roll < 45 else 34 if roll < 65 else 30
            elif RURAL: cls = 30 if roll < 34 else 31 if roll < 52 else 34 if roll < 66 else 32 if roll < 75 else 33 if roll < 84 else 35 if roll < 92 else 36
            elif fair: cls = 10 + roll % 5
            elif inTown: cls = 4 + min(3, roll // 27)
            elif area > 700: cls = 4 if roll < 35 else 8
            else: cls = 0 if roll < 46 else 1 if roll < 72 else 2 if roll < 90 else 3
        kinds[cls] += 1
        blob += struct.pack('<BBH', len(r), cls, int(min(hgt, 90) * 10)) + b''.join(struct.pack('<hh', round(x * CORNER), round(z * CORNER)) for x, z in r); count += 1
print(count, 'buildings', dict(sorted(kinds.items())), 'moved', len(moved), round(max(moved, default=0), 1), 'too close to the road:', dropped)

# ---- roller coasters
tracks = [e for e in load(F + '-named.json') if e['tags'].get('roller_coaster') == 'track']
print('tracks', collections.Counter(e['tags'].get('name') for e in tracks))

# ---- the road's own profile
up = np.array([at(heights, x, z, C) for x, z in line]); wet = np.array([at(toShore, x, z, S) < -3 for x, z in line])
for i in range(len(wet)):   # a path along the shore is no bridge
    if wet[i] and not wet[i - 1]:
        j = i
        while wet[j % len(wet)]: j += 1
        if j - i < 5: wet[i:j] = False
up = np.maximum(up, 2.6); up[wet] = 4.6
up = smooth(up[:, None], 14)[:, 0]
runs = [(i * 5) for i in range(len(wet)) if wet[i] and not wet[i - 1]], [(i * 5) for i in range(len(wet)) if not wet[i] and wet[i - 1]]
print('bridges', runs, 'heights', up.min().round(1), up.max().round(1), 'every 250 m', up[::50].round(0).astype(int).tolist())
step = 4
pts, n = line[::step], len(line)
if n % step and n % step < 3: pts = pts[:-1]
dd = np.hypot(line[:, None, 0] - pts[None, :, 0], line[:, None, 1] - pts[None, :, 1]); ii, jj = np.nonzero(dd < 60)
gap = [(round(dd[i, j]), i * 5) for i, j in zip(ii, jj) if min(abs(i - j * step), n - abs(i - j * step)) * 5 > 200]
print('legs closer than 60 m', min(gap) if gap else None)
open(OUT + '.road.txt', 'w').write(' '.join(f'{x:.1f},{z:.1f},{y:.1f}' for (x, z), y in zip(pts, up[::step])))

q8 = lambda a, k: np.clip(np.round(a * k), 0, 255).astype(np.uint8).tobytes()
g5 = green[:H, :W]
with open(OUT, 'wb') as f:
    f.write((b'PLC2' if RURAL else b'PLC1') + struct.pack('<hhHHHHI', X0, Z0, CW, CH, W, H, count))
    if RURAL:  # bigger place: coarser heights, coarser corners, and the greenery as runs of (value, length)
        f.write(struct.pack('<BBBB', C, S, 2, CORNER))
        flat = g5.ravel(); cut = np.r_[0, np.flatnonzero(np.diff(flat)) + 1, flat.size]; runs = b''.join(
            bytes([int(flat[a]), 255]) * ((b - a) // 255) + (bytes([int(flat[a]), (b - a) % 255]) if (b - a) % 255 else b'') for a, b in zip(cut, cut[1:]))
        f.write(struct.pack('<I', len(runs)))
    f.write(q8(heights, 2 if RURAL else 4)); f.write(np.clip(np.round(near), -127, 127).astype(np.int8).tobytes()); f.write(runs if RURAL else g5.tobytes()); f.write(blob)
if len(sys.argv) > 4:
    im = np.zeros((H, W, 3), np.uint8); im[..., 1] = g5; im[..., 0] = np.kron(np.clip(heights * 3, 0, 255), np.ones((C // S, C // S)))[:H, :W]; im[water] = (30, 60, 200)
    im = Image.fromarray(im); ImageDraw.Draw(im).line([px(p) for p in line] + [px(line[0])], fill='yellow', width=2); im.save(sys.argv[4])
