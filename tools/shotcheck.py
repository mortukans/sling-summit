#!/usr/bin/env python3
"""Measures ride screenshots: how much of the track is pure white, and is there a colour step at the horizon.

    python -I tools/shotcheck.py <picture or folder> [more ...] [--fail]

One JSON line per picture:
  white          % of the track area (x 4-78 %, y 45-84 % of the picture) that is pure white (all channels >= 250);
                 must stay below 3
  horizon_y      the row (in % of the height) with the straightest edge across the sky, or null
  edge_width     % of the sky columns that change at that row
  above, below   median colour just above and below it
  factor         below / above, per channel. A wall of fog darkens all three alike
  step           true = a visible straight step in the sky (must be false)
  ok             white < 3 and no step
A last line sums it up. With --fail the exit code is 1 when a picture is not ok. Only for pictures of a ride:
menus and cards have straight edges of their own (the default run on a folder takes 09_* and 10_ride*; the
tutorial card in 40_journey_riding counts as an edge).
Needs Pillow and numpy.
"""
import fnmatch
import json
import os
import sys

import numpy as np
from PIL import Image

RIDES = ("09_*", "10_ride*")
WHITE = 250          # all channels at least this = pure white
MAX_WHITE = 3.0      # %
MIN_STEP = 3.0       # brightness levels (0-255) a column must change by to count
MIN_EDGE = 45.0      # % of the sky columns that must change at the same row
MAX_SPREAD = .025    # how far the three channels' factors may lie apart: a veil is neutral, a hill or a beam is not


def pictures(args):
    for a in args:
        if os.path.isdir(a):
            for n in sorted(os.listdir(a)):
                stem, ext = os.path.splitext(n)
                if ext.lower() in (".png", ".jpg", ".jpeg") and any(fnmatch.fnmatch(stem, p) for p in RIDES):
                    yield os.path.join(a, n)
        else:
            yield a


def white_share(px):
    h, w, _ = px.shape
    part = px[int(h * .45):int(h * .84), int(w * .04):int(w * .78)]
    return float((part.min(axis=2) >= WHITE).mean() * 100)


def horizon(px):
    """The row where most sky columns get darker (or lighter) at once, by the same factor in all three channels."""
    h, w, _ = px.shape
    top, bottom = int(h * .20), int(h * .52)
    sky = px[top:bottom, int(w * .03):int(w * .78)].astype(np.float32)
    n = max(3, h // 330)                                    # rows averaged on each side
    c = np.cumsum(np.concatenate([np.zeros((1,) + sky.shape[1:], np.float32), sky]), axis=0)
    mean = (c[n:] - c[:-n]) / n                             # mean[i] = rows i ... i+n-1
    gap = 2                                                 # the edge itself is anti-aliased
    above, below = mean[:-(n + gap)], mean[n + gap:]
    diff = (below - above).mean(axis=2)
    ratio = below / np.maximum(above, 1)
    alike = ratio.max(axis=2) - ratio.min(axis=2) < .05     # the same factor in all channels = a veil, not an object
    veil = alike & (ratio.mean(axis=2) > .6) & (ratio.mean(axis=2) < 1.5)
    down, up = (veil & (diff < -MIN_STEP)).mean(axis=1), (veil & (diff > MIN_STEP)).mean(axis=1)
    score = np.maximum(down, up)
    y = int(score.argmax())
    cols = veil[y] & ((diff[y] < -MIN_STEP) if down[y] >= up[y] else (diff[y] > MIN_STEP))
    if not cols.any():
        return None
    a, b = np.median(above[y][cols], axis=0), np.median(below[y][cols], axis=0)
    return {"horizon_y": round((top + y + n + gap / 2) / h * 100, 1), "edge_width": round(float(score[y] * 100), 1),
            "above": [int(round(v)) for v in a], "below": [int(round(v)) for v in b],
            "factor": [round(float(q / max(p, 1)), 2) for p, q in zip(a, b)]}


def check(path):
    with Image.open(path) as im:
        px = np.asarray(im.convert("RGB"))
    out = {"file": os.path.basename(path), "white": round(white_share(px), 1)}
    out.update(horizon(px) or {"horizon_y": None, "edge_width": 0.0, "above": None, "below": None, "factor": None})
    f = out["factor"]
    out["step"] = f is not None and out["edge_width"] >= MIN_EDGE and max(f) - min(f) <= MAX_SPREAD
    out["ok"] = out["white"] < MAX_WHITE and not out["step"]
    return out


def main(argv):
    fail = "--fail" in argv
    results = []
    for p in pictures([a for a in argv if not a.startswith("--")]):
        try:
            r = check(p)
        except (OSError, ValueError) as e:
            r = {"file": os.path.basename(p), "error": str(e), "ok": False}
        results.append(r)
        print(json.dumps(r), flush=True)
    if not results:
        print(__doc__)
        return 2
    bad = [r["file"] for r in results if not r["ok"]]
    print(json.dumps({"pictures": len(results), "ok": len(results) - len(bad), "not_ok": bad}))
    return 1 if fail and bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
