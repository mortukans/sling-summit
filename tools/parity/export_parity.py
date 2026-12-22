"""Exports parity fixtures for SummitParityTests from the designers' reference sim (trackkit.py).

usage (from outside the hand-off folder):
  python -I tools/parity/export_parity.py <wintermap tools dir with trackkit.py> app/SlingSummitTests/Fixtures \
      timber=app/SlingSummit/Resources/Art3D/timber/timber.json aurora=... express=...

Base rules: trackkit.RideSim, unchanged. The reference kit has none of the map mechanics, so they are
added here in a separate subclass, each a line-by-line copy of its own spec:
  rings  - maps/aurora/sim_ext.py (Crystal Observatory)
  wheel  - GreatWheel / WheelRide in build12 code/MapMechanics.swift (Timber); the bot lets go at aBot
  trains - OncomingTrain in build12 code/MapMechanics.swift (Runaway Express, marks meetA / meetB)
"""
import json, math, sys

sys.path.insert(0, sys.argv[1])
import trackkit as K

DT = K.DT


class Train:
    SPEED, HALF = 27.0, 1.65

    def __init__(self, i, x, meet, length, trigger):
        self.i, self.x, self.meet, self.length, self.trigger = i, x, meet, length, trigger
        self.front = None; self.done = False; self.hit = False


class MechSim(K.RideSim):
    def __init__(self, course, data, tier):
        line = data["centreline"]["line"]; res = data["centreline"]["res"]
        super().__init__(course, tier, tier, power=1.0, steer_fn=lambda d: line[min(len(line) - 1, max(0, int(round(d / res))))])
        self.s.rings = 0; self.s.ringCoins = 0
        self.wheels = [o for o in data["objects"] if o["type"] == "wheel"]
        self.wheel = None          # (object, angle, time) while riding
        m = data["marks"]
        self.trains = []
        if "meetA" in m and "meetB" in m:
            self.trains = [Train(0, -2.2, m["meetA"], 78, m["meetA"] - 104), Train(1, 2.2, m["meetB"], 62, m["meetB"] - 90)]
        self.avg = self.s.v

    # rings (sim_ext.py)
    def _objects(self, d0):
        super()._objects(d0)
        s = self.s
        if not s.air:
            return
        for o in self.c.objects_between(d0, s.d):
            if o["type"] != "ring" or o["id"] in self.taken:
                continue
            if d0 <= o["d"] <= s.d and abs(s.x - o["x"]) <= 1.2 and abs(s.y + 0.5 - o["y"]) <= 1.2:
                self.taken.add(o["id"])
                sp = math.hypot(s.vd, s.vy)
                k = min(K.MAX_SPEED, sp + 2.0) / max(1e-6, sp)
                s.vd *= k; s.vy *= k
                s.v = math.hypot(s.vd, s.vy)
                s.rings += 1; s.ringCoins += 5
                self.ev("ring", id=o["id"])

    def step(self):
        s = self.s
        if s.ended:
            return
        if self.wheel is not None:
            return self._wheel_step()
        super().step()
        self._mechanics()

    # the Great Wheel
    def _wheel_step(self):
        s = self.s
        w, a, t = self.wheel
        d0 = s.d
        self._steer(K.STEER * 0.5)
        t += DT
        om = w["w0"] + (w["w1"] - w["w0"]) * K.smooth(t / w["ramp"])
        a += om * DT
        self.wheel = (w, a, t)
        s.d = w["cd"] - w["R"] * math.cos(a)
        s.y = w["cy"] + w["R"] * math.sin(a)
        s.v = om * w["R"]
        s.t += DT
        self._objects(d0)
        if (a >= w["aBot"] and a >= w["aMin"]) or a >= w["aMax"]:
            self.wheel = None
            self._takeoff(s.v * math.sin(a), s.v * math.cos(a), s.d, s.y, False, kicker=w["id"])

    def _mechanics(self):
        s = self.s
        for w in self.wheels:
            if (w["id"] not in self.taken and s.air and not s.ended
                    and w["d"] <= s.d < w["d"] + 3 and abs(s.y - w["y"]) < 7):
                self.taken.add(w["id"])
                self.wheel = (w, w["a0"], 0.0)
                s.trickArmed = s.trickDone = False
                self.ev("wheel", id=w["id"])
        if not s.ended:
            for tr in self.trains:
                if tr.done:
                    continue
                if tr.front is None:
                    if s.d > tr.trigger:
                        tr.front = tr.meet + Train.SPEED * (tr.meet - s.d) / max(10.0, self.avg + 1.2)
                    continue
                tr.front -= Train.SPEED * DT
                if tr.front + tr.length < s.d:
                    tr.done = True; continue
                if s.d >= tr.front - 0.3 and s.d <= tr.front + tr.length and abs(s.x - tr.x) < Train.HALF + K.SLED_HALF:
                    s.x = tr.x - (-1 if tr.x < 0 else 1) * (Train.HALF + K.SLED_HALF + 0.25)
                    if not tr.hit:
                        tr.hit = True
                        s.v *= K.SPEED_KEPT_ON_HIT; s.hits += 1; s.wobble = K.WOBBLE
                        self.ev("hit", id="train%d" % (tr.i + 1))
        self.avg += (s.v - self.avg) * 0.04


def main():
    out = sys.argv[2]
    for arg in sys.argv[3:]:
        name, path = arg.split("=", 1)
        data = json.load(open(path))
        course = K.Course(data)
        fx = {}
        for tier in (1, 5, 10):
            sim = MechSim(course, data, tier)
            n = 0
            while not sim.s.ended and n < 60 * 700:
                sim.step(); n += 1
            s = sim.s
            keep = {"takeoff", "kicker", "land", "target", "bonk", "finish", "ring", "wheel", "hit"}
            ev = [{"name": e["name"], "d": e["d"], "on": e.get("on"), "id": e.get("id")} for e in sim.events if e["name"] in keep]
            fx[str(tier)] = {"events": ev, "coins": s.coins, "targetCoins": s.targetCoins, "ringCoins": s.ringCoins,
                             "flakes": s.flakes, "tricks": s.tricks, "t": round(s.t, 4), "finished": s.finished,
                             "hits": s.hits, "bonks": s.bonks}
            print(f"{name} tier {tier}: finished={s.finished} d={s.d:.1f} t={s.t:.2f} coins={s.coins} flakes={s.flakes} "
                  f"rings={s.rings} hits={s.hits} bonks={s.bonks} hard={s.hard} maxAir={s.maxAir:.2f} events={len(ev)}")
        with open(f"{out}/{name}_parity.json", "w") as f:
            json.dump(fx, f, indent=1)


main()
