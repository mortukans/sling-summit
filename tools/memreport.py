"""Peak memory of the simulator's graphics service. Input: a folder with memory.txt (samples) and, if there, marks.txt."""
import os, re, sys
d = sys.argv[1]
unit = {"B": 1e-6, "K": 1e-3, "M": 1.0, "G": 1024.0}
samples, now = [], 0
for line in open(os.path.join(d, "memory.txt"), encoding="utf-8", errors="replace"):
    if line.startswith("T "): now = int(line[2:]); continue
    m = re.match(r"(\S+)\s+([0-9.]+)([BKMG])", line)
    if m: samples.append((now, m[1], float(m[2]) * unit[m[3]]))
gpu = [(t, v) for t, n, v in samples if n.startswith("SimMetal")]; app = [(t, v) for t, n, v in samples if n == "SlingSummit"]
if not gpu: print("no samples of SimMetalHost"); sys.exit()
print("memory of the graphics service: peak %d MB" % max(v for _, v in gpu))
marks = []
if os.path.exists(os.path.join(d, "marks.txt")):
    marks = [(int(l.split(" ", 1)[0]), l.split(" ", 1)[1].strip()) for l in open(os.path.join(d, "marks.txt"))]
for (t0, name), (t1, _) in zip(marks, marks[1:]):
    g = [v for t, v in gpu if t0 + 3 <= t < t1]; a = [v for t, v in app if t0 + 3 <= t < t1]
    if g: print("MEM %-14s start %5d  peak %5d  end %5d MB | app peak %5d MB" % (name, g[0], max(g), g[-1], max(a or [0])))
