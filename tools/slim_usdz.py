"""Takes the copies of shared pictures out of the map files.

Every chunk and object in Resources/Art3D/<map> used to embed its own full copy of pictures the app also has as shared files
(Art3D/<map>/textures or Art3D/textures). SharedTextures (MapStreamer.swift) swaps them after loading, but until then all
copies are decoded: hundreds of MB. This writes the same USDZ with a 12 px placeholder for each picture that is byte for byte
one of the shared files AND that SharedTextures will swap. Geometry and materials stay untouched.

    python tools/slim_usdz.py app/SlingSummit/Resources/Art3D <out folder> [map ...]
"""
import hashlib, io, os, sys, tempfile, zipfile
from pathlib import Path
from PIL import Image
from pxr import Sdf, Usd, UsdShade

MAPS = ["summit", "harbor", "timber", "aurora", "express", "clockwork", "boiling", "stormridge"]
GENERIC = {"track_packed": "packed_v2", "terrain_snow": "snow_v2", "snowbank": "snowbank_v2", "ice": "ice_v2",
           "cliff_ice_rock": "cliff_v2", "deep_snow": "deep_v2", "halfpipe_wall": "wall_v2", "lake_ice": "lake_v2"}


def swapped(root: Path, m: str, material: str) -> set:
    """The files SharedTextures.slots puts on this material (keep in step with MapStreamer.swift)."""
    own = root / m / "textures"
    if (own / f"{material}.jpg").exists():
        if material.startswith("ground_"): return set()
        return {own / f"{material}{x}.jpg" for x in ("", "_e", "_glow", "_n")}
    s = root / "textures"
    if material in GENERIC: return {s / f"tex_{m}_{GENERIC[material]}.jpg"}
    if m == "timber" and material in ("strips", "glow"): return {s / "tex_timber_paint.jpg"}
    if m == "timber" and material.startswith(("sign", "world2_")): return {s / f"tex_timber_{material}.jpg"}
    if m == "express" and material == "strips": return {s / "tex_express_trees.jpg"}
    if m == "express" and material == "props": return {s / "tex_express_atlas.jpg", s / "tex_express_emissive.jpg"}
    if m == "aurora" and material in ("aurora_road_top", "star_stream"): return {s / "tex_aurora_road.jpg"}
    return set()


def replaceable(root: Path, m: str, src: Path, z: zipfile.ZipFile) -> dict:
    """Archive name -> placeholder bytes, only if every material that uses the picture will have it swapped."""
    users = {}
    stage = Usd.Stage.Open(str(src))
    for p in stage.Traverse():
        if not p.IsA(UsdShade.Material): continue
        for q in Usd.PrimRange(p):
            f = UsdShade.Shader(q).GetInput("file") if q.IsA(UsdShade.Shader) else None
            if f and f.Get(): users.setdefault(f.Get().path.removeprefix("./"), set()).add(p.GetName())
    out = {}
    for name in z.namelist():
        if not name.lower().endswith(".jpg") or name not in users: continue
        data = z.read(name)
        img = Image.open(io.BytesIO(data))
        if img.width * img.height <= 128 * 128: continue
        md5 = hashlib.md5(data).digest()
        if all(any(f.exists() and hashlib.md5(f.read_bytes()).digest() == md5 for f in swapped(root, m, mat)) for mat in users[name]):
            b = io.BytesIO()
            img.convert("RGB").resize((12, 12), Image.LANCZOS).save(b, "JPEG", quality=92)
            out[name] = b.getvalue()
    return out


def slim(root: Path, m: str, src: Path, dst: Path):
    with zipfile.ZipFile(src) as z:
        small = replaceable(root, m, src, z)
        if not small: return None
        dst.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory() as tmp:
            w = Sdf.ZipFileWriter.CreateNew(str(dst))
            for n, name in enumerate(z.namelist()):                      # same order: the first file is the scene
                f = Path(tmp) / f"{n}{Path(name).suffix}"
                f.write_bytes(small.get(name) or z.read(name))
                w.AddFile(str(f), name)
            w.Save()
            del w
    with zipfile.ZipFile(src) as a, zipfile.ZipFile(dst) as b:
        assert a.namelist() == b.namelist(), src
        assert all(n in small or a.read(n) == b.read(n) for n in a.namelist()), src
    assert Usd.Stage.Open(str(dst)), dst
    return len(small), src.stat().st_size, dst.stat().st_size


if __name__ == "__main__":
    root, out = Path(sys.argv[1]), Path(sys.argv[2])
    for m in sys.argv[3:] or MAPS:
        r = [x for f in sorted((root / m).rglob("*.usdz")) if (x := slim(root, m, f, out / f.relative_to(root)))]
        print(f"{m}: {len(r)} files, {sum(x[0] for x in r)} pictures, {sum(x[1] for x in r) / 1e6:.0f} -> {sum(x[2] for x in r) / 1e6:.0f} MB", flush=True)
