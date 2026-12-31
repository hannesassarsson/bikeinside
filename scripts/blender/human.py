"""An anatomical human in cycling position, from MakeHuman's CC0 base mesh, shape
targets, skeleton and weights (data only; https://github.com/makehumancommunity/makehuman,
assets released as CC0 1.0). Everything is returned in Pedly's bike frame:
+X forward, +Y up, +Z right, metres.
"""

import json
import math
import os

import numpy as np


def _norm(v):
    return v / max(np.linalg.norm(v), 1e-9)


def rot(axis, deg):
    a = _norm(np.asarray(axis, float))
    t = math.radians(deg)
    K = np.array([[0, -a[2], a[1]], [a[2], 0, -a[0]], [-a[1], a[0], 0]])
    return np.eye(3) + math.sin(t) * K + (1 - math.cos(t)) * K @ K


def two_bone(a, c, l1, l2, pole):
    d = c - a
    dist = min(np.linalg.norm(d), l1 + l2 - 1e-4)
    u = _norm(d)
    k = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
    return a + u * k + _norm(pole - u * pole.dot(u)) * math.sqrt(max(l1 * l1 - k * k, 0))


def frame(d, n):
    x = _norm(d)
    y = _norm(n - x * n.dot(x))
    return np.stack([x, y, np.cross(x, y)], axis=1)


class Human:
    def __init__(self, data, shape, height):
        """`shape`: {target path under targets/: weight}; `height` in metres."""
        V, self.groups, cur = [], {}, None
        for line in open(os.path.join(data, "3dobjs/base.obj")):
            if line.startswith("v "):
                V.append([float(x) for x in line.split()[1:4]])
            elif line.startswith("g "):
                cur = self.groups.setdefault(line.split()[1], [])
            elif line.startswith("f "):
                f = [int(t.split("/")[0]) - 1 for t in line.split()[1:]]
                cur.append(f[:3] if len(f) == 4 and f[3] == f[0] else f)
        V = np.array(V)
        for name, w in shape.items():
            for line in open(os.path.join(data, "targets", name + ".target")):
                if line.startswith("#") or not line.strip():
                    continue
                i, x, y, z = line.split()
                V[int(i)] += w * np.array([float(x), float(y), float(z)])
        body = V[:13380]
        V = (V - [0, body[:, 1].min(), 0]) * (height / np.ptp(body[:, 1]))
        self.rest = np.stack([V[:, 2], V[:, 1], -V[:, 0]], axis=1)      # MakeHuman (x left, z front) -> bike frame
        sk = json.load(open(os.path.join(data, "rigs/default.mhskel")))
        self.bones = sk["bones"]
        J = {k: self.rest[v].mean(axis=0) for k, v in sk["joints"].items()}
        self.head = {b: J[v["head"]] for b, v in self.bones.items()}
        self.tail = {b: J[v["tail"]] for b, v in self.bones.items()}
        self.names = list(self.bones)
        self.W = np.zeros((len(V), len(self.names)))
        for b, lst in json.load(open(os.path.join(data, "rigs/default_weights.mhw")))["weights"].items():
            for i, w in lst:
                self.W[i, self.names.index(b)] = w
        s = self.W.sum(axis=1, keepdims=True)
        self.W[s[:, 0] == 0, self.names.index("root")] = 1
        self.W /= np.maximum(self.W.sum(axis=1, keepdims=True), 1e-9)

    def length(self, a, b):
        return float(np.linalg.norm(self.head[a] - self.head[b]))

    def seat(self, hip, pitches, leg, arm):
        """Poses the body. pitches: forward lean per spine bone (degrees); leg(side, hip, l1, l2) ->
        (knee, ankle, foot_pitch); arm(side, shoulder, l1, l2) -> (elbow, wrist, hand_forward, palm, curls)."""
        G = {}
        F = np.array([0, 0, 1.0])

        def child(b, parent, R):
            Rp, tp = G[parent]
            h = Rp @ self.head[b] + tp
            G[b] = (R, h - R @ self.head[b])

        def about(b, R, at):
            G[b] = (R, at - R @ self.head[b])

        R0 = rot(F, -pitches["root"])
        mid = (self.head["upperleg01.L"] + self.head["upperleg01.R"]) / 2
        G["root"] = (R0, np.asarray(hip, float) - R0 @ mid)
        prev = "root"
        for b in ("spine05", "spine04", "spine03", "spine02", "spine01", "neck01", "neck02", "neck03", "head"):
            child(b, prev, rot(F, -pitches[b]))
            prev = b
        self.joints = {"hip": np.asarray(hip, float)}
        for s, S in ((-1, "L"), (1, "R")):
            G["pelvis." + S] = G["root"]
            # leg
            h = G["root"][0] @ self.head["upperleg01." + S] + G["root"][1]
            K0, A0 = self.head["lowerleg01." + S], self.head["foot." + S]
            H0 = self.head["upperleg01." + S]
            knee, ankle, fp = leg(s, h, np.linalg.norm(K0 - H0), np.linalg.norm(A0 - K0))
            n0, n1 = np.array([0, 0, -1.0]), np.cross(knee - h, ankle - knee)
            Rt = frame(knee - h, n1) @ frame(K0 - H0, n0).T
            Rs = frame(ankle - knee, n1) @ frame(A0 - K0, n0).T
            for b in ("upperleg01.", "upperleg02."):
                G[b + S] = (Rt, h - Rt @ H0)
            for b in ("lowerleg01.", "lowerleg02."):
                G[b + S] = (Rs, knee - Rs @ K0)
            about("foot." + S, rot(F, -math.degrees(fp)), ankle)
            # shoulder girdle: reaching forward spreads and lifts the shoulder blades
            Rc = rot([0, 1, 0], 16 * s) @ rot([1, 0, 0], 0)
            child("clavicle." + S, "spine01", G["spine01"][0] @ Rc)
            child("shoulder01." + S, "clavicle." + S, G["spine01"][0] @ rot([0, 1, 0], 26 * s))
            Rj, tj = G["shoulder01." + S]
            sh = Rj @ self.head["upperarm01." + S] + tj
            S0, E0, W0 = (self.head[b + S] for b in ("upperarm01.", "lowerarm01.", "wrist."))
            elbow, wrist, fwd, palm, curls = arm(s, sh, np.linalg.norm(E0 - S0), np.linalg.norm(W0 - E0))
            n0, n1 = np.cross(E0 - S0, W0 - E0), np.cross(elbow - sh, wrist - elbow)
            Ru = frame(elbow - sh, n1) @ frame(E0 - S0, n0).T
            Rf = frame(wrist - elbow, n1) @ frame(W0 - E0, n0).T
            for b in ("upperarm01.", "upperarm02."):
                G[b + S] = (Ru, sh - Ru @ S0)
            G["lowerarm01." + S] = (Rf, elbow - Rf @ E0)
            # hand: fingers forward, palm as asked; the forearm shares the twist
            k = {i: self.head[f"finger{i}-1.{S}"] for i in range(1, 6)}
            f0 = _norm((k[3] + k[4]) / 2 - W0)
            side0 = _norm(k[2] - k[5])
            p0 = _norm(np.cross(f0, side0)) * -s
            Rh = frame(fwd, palm) @ frame(f0, p0).T
            ax = _norm(wrist - elbow)
            q = Rh @ Rf.T
            tw = math.degrees(2 * math.atan2(np.array([q[2, 1] - q[1, 2], q[0, 2] - q[2, 0], q[1, 0] - q[0, 1]]).dot(ax) / 2,
                                             1 + np.trace(q)) * 1.0)
            Rl = rot(ax, tw * 0.55) @ Rf
            G["lowerarm02." + S] = (Rl, wrist - Rl @ W0)
            about("wrist." + S, Rh, wrist)
            side1 = Rh @ side0
            for m in range(1, 5):
                G[f"metacarpal{m}.{S}"] = G["wrist." + S]
            hinge = _norm(np.cross(Rh @ f0, Rh @ p0))      # turns forward into the palm
            for i in range(1, 6):
                par = "wrist." + S if i == 1 else f"metacarpal{i - 1}.{S}"
                acc = np.eye(3)
                for j in range(1, 4):
                    a = curls[i][j - 1]
                    axis = hinge
                    if i == 1:   # the thumb closes across the palm
                        axis = _norm(np.cross(Rh @ f0 * 0.2 + side1, Rh @ p0 * 0.9 - side1 * 0.3))
                    acc = rot(axis, a) @ acc
                    child(f"finger{i}-{j}.{S}", par, acc @ Rh)
                    par = f"finger{i}-{j}.{S}"
            self.joints[S] = dict(hip=h, knee=knee, ankle=ankle, foot=fp, shoulder=sh, elbow=elbow, wrist=wrist)
        self.joints["neck"] = G["neck01"][0] @ self.head["neck01"] + G["neck01"][1]
        self.joints["headpivot"] = G["head"][0] @ self.head["head"] + G["head"][1]
        # everything else (face, toes, breast) follows its parent
        for b in self.names:
            chain = []
            c = b
            while c not in G:
                chain.append(c)
                c = self.bones[c]["parent"]
            for x in chain:
                G[x] = G[c]
        self.G = G
        RR = np.stack([G[b][0] for b in self.names])
        TT = np.stack([G[b][1] for b in self.names])
        P = np.einsum("bij,vj->vbi", RR, self.rest) + TT[None]
        self.posed = np.einsum("vb,vbi->vi", self.W, P)
        return self.posed


MALE = {
    **{f"macrodetails/{r}-male-young": 1 / 3 for r in ("african", "asian", "caucasian")},
    "macrodetails/universal-male-young-averagemuscle-averageweight": 0.30,
    "macrodetails/universal-male-young-maxmuscle-averageweight": 0.25,
    "macrodetails/universal-male-young-averagemuscle-minweight": 0.25,
    "macrodetails/universal-male-young-maxmuscle-minweight": 0.20,
    "macrodetails/proportions/male-young-averagemuscle-averageweight-idealproportions": 0.4,
}
