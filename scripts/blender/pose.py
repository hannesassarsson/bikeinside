"""The seated riding position the body is modelled in (bike frame, 180 cm rider)."""

import math

import numpy as np

from human import _norm, rot, two_bone

HIP = (-0.19, 1.055, 0.0)
FOOT_PITCH = 0.2
FOOT = np.array([-0.112, 0.089, 0.0])      # ankle relative to the pedal axle, foot level
CRANK = -60
WRIST = np.array([0.478, 0.905, 0.205])   # right wrist, hands on the hoods
PITCH = dict(root=33, spine05=39, spine04=45, spine03=50, spine02=54, spine01=55, neck01=42, neck02=28, neck03=16, head=6)


def leg(s, hip, l1, l2):
    a = math.radians(CRANK)
    pedal = np.array([0.17 * math.cos(a), 0.29 + 0.17 * math.sin(a), 0.112 * s])
    ankle = pedal + rot([0, 0, 1], -math.degrees(FOOT_PITCH)) @ FOOT
    k = two_bone(hip * [1, 1, 0], ankle * [1, 1, 0], l1, l2, np.array([1, 0.3, 0]))
    k[2] = 0.105 * s
    return k, ankle, FOOT_PITCH


def arm(s, shoulder, l1, l2):
    w = WRIST * [1, 1, s]
    e = two_bone(shoulder, w, l1, l2, np.array([-0.45, -0.7, 0.38 * s]))
    fwd = _norm(np.array([1.0, 0.02, -0.06 * s]))
    palm = _norm(np.array([0.0, -0.80, -0.60 * s]))
    curls = {1: (10, 15, 15), 2: (38, 48, 30), 3: (48, 55, 32), 4: (52, 58, 34), 5: (52, 58, 34)}
    return e, w, fwd, palm, curls


def seat(h):
    return h.seat(HIP, PITCH, leg, arm)
