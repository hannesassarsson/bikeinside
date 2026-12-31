#!/usr/bin/env python3
"""Turns saved map data into a real place for Pedly: heights, shoreline, greenery,
buildings and roller-coaster tracks in one small file, and the road as text.

    python3 -I scripts/make_place.py <folder with saved map data> <output .bin> [preview.png]

The folder holds Overpass results (dj*.json) from OpenStreetMap (© OpenStreetMap
contributors, ODbL) and Terrarium height tiles (h<x>_<y>.png, zoom 14; EU-DEM, produced
using Copernicus data and information funded by the European Union). Fetched once; the
app never talks to a map service. x is metres east and z metres south of (LAT0, LON0).
"""
import json, math, struct, sys, heapq, collections, re
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SRC, OUT = sys.argv[1], sys.argv[2]
LAT0, LON0 = 59.3265, 18.13
KX, KZ = 111320 * math.cos(math.radians(LAT0)), 111400
X0, Z0, X1, Z1 = -3100, -1750, 2250, 1400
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
roads = load('dj-roads.json') + [e for e in load('dj.json') if 'highway' in e['tags']]
graph, xy, seen = collections.defaultdict(dict), {}, set()
COST = {'footway': 1.25, 'path': 1.2, 'track': 1.05, 'service': 1.2, 'pedestrian': 1.3}
for w in roads:
    if w['id'] in seen or w['tags'].get('tunnel'): continue
    seen.add(w['id'])
    q = [(round(g['lat'], 7), round(g['lon'], 7)) for g in w['geometry']]
    for n in q: xy[n] = P(dict(lat=n[0], lon=n[1]))
    for a, b in zip(q, q[1:]):
        c = math.dist(xy[a], xy[b]) * COST.get(w['tags']['highway'], 1)
        for u, v in ((a, b), (b, a)): graph[u][v] = min(c, graph[u].get(v, 1e9))
VIA = [(59.33160, 18.09362), (59.32808, 18.09659), (59.32424, 18.0990), (59.32320, 18.1104), (59.32399, 18.11705), (59.32282, 18.12528),
       (59.32329, 18.1351), (59.32329, 18.1446), (59.32079, 18.15252), (59.32177, 18.15473), (59.32269, 18.15347), (59.32985, 18.13206),
       (59.33050, 18.1325), (59.33283, 18.12813), (59.33366, 18.12547), (59.33312, 18.12148), (59.33366, 18.11262), (59.33334, 18.10407), (59.33255, 18.09837)]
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
for _ in range(400):  # round off only the corners that are too tight for a road
    turn = turning(line)
    if turn.max() < 1 / 30: break
    w = smooth((turn > 1 / 32).astype(float)[:, None], 4); w = np.minimum(w / w.max(), 1)
    line = line * (1 - w) + smooth(line, 2) * w
    line, length = resample(line, 5)
line = np.roll(line, 44, 0)  # start 220 m earlier, so the ride begins by rolling over the bridge
turn = turning(line)
print('road', round(length), 'm, tightest radius', round(1 / turn.max()), 'm at', np.round(line[turn.argmax()]))

# ---- water: draw the shores, pour water in the middle
S = 5; W, H = (X1 - X0) // S, (Z1 - Z0) // S
px = lambda p: ((p[0] - X0) / S, (p[1] - Z0) / S)
shore = Image.new('L', (W, H), 0); d = ImageDraw.Draw(shore)
natural = [e for e in load('dj.json') if 'natural' in e['tags']]
for e in natural:
    if e['tags']['natural'] == 'coastline': d.line([px(p) for p in next(rings(e))[0]], fill=1)
for lat, lon in [(59.319794, 18.12889), (59.3303, 18.105), (59.3215, 18.09)]:
    x, z = px(P(dict(lat=lat, lon=lon)))
    if shore.getpixel((int(x), int(z))) == 0: ImageDraw.floodfill(shore, (int(x), int(z)), 1)
for e in natural:
    if e['tags']['natural'] == 'water':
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
    n = 2 ** 14; lat, lon = LAT0 - z / KZ, LON0 + x / KX
    tx, ty = (lon + 180) / 360 * n, (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n
    t = tiles.get((int(tx), int(ty)))
    if t is None: return 0
    r, g, b = t[int(ty % 1 * 256), int(tx % 1 * 256)]
    return r * 256 + g + b / 256 - 32768
C = 10; CW, CH = (X1 - X0) // C, (Z1 - Z0) // C
raw = np.array([[max(0, height(X0 + c * C, Z0 + r * C)) for c in range(CW)] for r in range(CH)])
near = toShore[::2, ::2][:CH, :CW]
# The data's level in the still water of Djurgårdsbrunnsviken is what the sea should be. Other water
# has blocky artefacts, so only land counts, and it slopes down to the shore of the map.
sea = np.median([height(x, z) for x in range(-1000, -300, 40) for z in range(-500, -420, 20) if toShore[(z - Z0) // S, (x - X0) // S] < -15])
print('height data has the sea at', round(sea, 1))
land = (near > 12).astype(float)
def blur(a, s):
    k = np.exp(-0.5 * (np.arange(-12, 13) / s) ** 2); k /= k.sum()
    a = np.apply_along_axis(lambda v: np.convolve(np.pad(v, 12, 'edge'), k, 'valid'), 0, a)
    return np.apply_along_axis(lambda v: np.convolve(np.pad(v, 12, 'edge'), k, 'valid'), 1, a)
heights = blur(np.clip(raw - sea, 0, 60) * land, 2.5) / np.maximum(blur(land, 2.5), 1e-3)
heights = np.where(near > 0, np.minimum(heights, 1.2 + near * 0.16), 0)
def at(a, x, z, s): return a[min(max(int(round((z - Z0) / s)), 0), a.shape[0] - 1), min(max(int(round((x - X0) / s)), 0), a.shape[1] - 1)]

# ---- greenery: 0 house, 40 street or yard, 110 garden, 150 lawn, 255 wood
buildings = load('dj-build.json')
houses = Image.new('L', (W, H), 0); d = ImageDraw.Draw(houses)
for e in buildings:
    for r, outer in rings(e):
        if len(r) > 2: d.polygon([px(p) for p in r], fill=255 if outer else 0)
town = np.array(houses.filter(ImageFilter.GaussianBlur(12))) / 255.0
green = Image.fromarray(np.where(town > 0.2, 40, 110).astype(np.uint8)); d = ImageDraw.Draw(green)
for f, v in (('dj-grass.json', 150), ('dj-wood.json', 255)):
    for e in load(f):
        for r, outer in rings(e):
            if len(r) > 2 and outer: d.polygon([px(p) for p in r], fill=v)
for w in roads:
    t = w['tags']['highway']
    if t not in ('footway', 'path', 'track', 'cycleway'): d.line([px(P(g)) for g in w['geometry']], fill=40, width=2)
grown = np.array(houses.filter(ImageFilter.MaxFilter(3)))
green = np.where(grown > 0, 0, np.array(green)).astype(np.uint8)

# ---- buildings
OWN = {'Nordiska museet', 'Vasamuseet', 'Eclipse', 'torn', 'Fritt fall', 'Katapulten', 'Bredablick', 'Kaknästornet', 'Jetline', 'Sollidenscenen'}
SPECIAL = {'Rosendals slott': 20, 'Thielska galleriet': 21, 'Prins Eugens Waldemarsudde': 22, 'Liljevalchs konsthall': 23, 'Cirkus': 24, 'Biologiska museet': 25,
           'Hasselbacken': 26, 'Etnografiska museet': 27, 'Sjöhistoriska museet': 28, 'Djurgårdsbrunns värdshus': 22, 'Abbamuseet': 29, 'Alkärrshallen': 23}
named = {e['tags']['name']: P(e.get('center') or e) for e in load('dj-named.json') if 'tourism' in e['tags'] and 'name' in e['tags']}
def simplify(r, eps):
    if len(r) < 3: return r
    a, b = np.array(r[0]), np.array(r[-1]); ab = b - a; L = math.hypot(*ab) or 1e-9
    ds = [abs(ab[0] * (p[1] - a[1]) - ab[1] * (p[0] - a[0])) / L for p in r[1:-1]]
    i = int(np.argmax(ds))
    return simplify(r[:i + 2], eps)[:-1] + simplify(r[i + 1:], eps) if ds[i] > eps else [r[0], r[-1]]
inside = lambda p, r: sum((a[1] > p[1]) != (b[1] > p[1]) and p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0] for a, b in zip(r, r[1:] + r[:1])) % 2 == 1
blob, count, dropped, kinds = b'', 0, [], collections.Counter()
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
        dense = [(a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u) for a, b in zip(r, r[1:] + r[:1]) for u in np.linspace(0, 1, max(2, int(math.dist(a, b) / 3)), endpoint=False)]
        gap = min(np.hypot(*(line - p).T).min() for p in dense)
        if gap < 7.5: dropped.append((name, round(gap, 1), round(area))); continue
        if at(toShore, cx, cz, S) < -4 and area < 150: continue
        inTown = at(town, cx, cz, S) > 0.2 and (cz < -560 and cx < -900 or cx < -2300 or cz > 900)
        try: hgt = float(re.match(r'[\d.]+', t.get('height', '')).group())
        except AttributeError:
            try: hgt = float(t['building:levels']) * 3.3 + 0.8
            except (KeyError, ValueError): hgt = 19 if inTown and area > 180 else 3 if area < 40 else 4.6 if area < 130 else 7 if area < 500 else 10
        roll = (int(e['id']) * 2654435761 >> 8) % 100
        cls = SPECIAL.get(name) or next((SPECIAL[n] for n, p in named.items() if n in SPECIAL and inside(p, r)), None)
        if cls is None:
            fair = -2070 < cx < -1780 and 290 < cz < 470
            if fair: cls = 10 + roll % 5
            elif inTown: cls = 4 + min(3, roll // 27)
            elif area > 700: cls = 4 if roll < 35 else 8
            else: cls = 0 if roll < 46 else 1 if roll < 72 else 2 if roll < 90 else 3
        kinds[cls] += 1
        blob += struct.pack('<BBH', len(r), cls, int(min(hgt, 90) * 10)) + b''.join(struct.pack('<hh', round(x * 10), round(z * 10)) for x, z in r); count += 1
print(count, 'buildings', dict(sorted(kinds.items())), 'too close to the road:', dropped)

# ---- roller coasters
tracks = [e for e in load('dj-named.json') if e['tags'].get('roller_coaster') == 'track']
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
    f.write(b'PLC1' + struct.pack('<hhHHHHI', X0, Z0, CW, CH, W, H, count))
    f.write(q8(heights, 4)); f.write(np.clip(np.round(near), -127, 127).astype(np.int8).tobytes()); f.write(g5.tobytes()); f.write(blob)
if len(sys.argv) > 3:
    im = np.zeros((H, W, 3), np.uint8); im[..., 1] = g5; im[..., 0] = np.kron(q := np.clip(heights * 5, 0, 255), np.ones((2, 2)))[:H, :W]; im[water] = (30, 60, 200)
    im = Image.fromarray(im); ImageDraw.Draw(im).line([px(p) for p in line] + [px(line[0])], fill='yellow', width=2); im.save(sys.argv[3])
