"""Build a data-only visual library from a reviewed Resources directory.

The app pins the manifest digest. For a new edition, review every input and
update CastArchive.manifestID in your own build before distributing the pair.
"""
from pathlib import Path
from hashlib import sha256
import argparse
import json
import os
import struct
import tempfile
import unicodedata

ROLES = {"星见雅", "仪玄", "叶瞬光", "大挽昼", "中挽昼", "小挽昼", "千夏", "蕾米埃尔"}
FOLDERS = {"Packs", "Plumes", "PoseFrames", "Poses", "Shows", "Stride", "Idles"}
EXCLUDE = {"Packs/蕾米埃尔/官网立绘.png", "Plumes/三视图原稿.png"}
TYPES = {".webp", ".png", ".jpg", ".json", ".frames"}

def payloads(root):
    for part in sorted(FOLDERS | {"Stage.json", "PoseBones.json"}):
        item = root / part
        if not item.exists() or item.is_symlink():
            raise ValueError(part)
        for p in (sorted(item.rglob("*")) if item.is_dir() else [item]):
            if p.is_symlink():
                raise ValueError(p)
            if not p.is_file() or p.suffix.lower() not in TYPES or p.name.startswith("."):
                continue
            rel = unicodedata.normalize("NFC", p.relative_to(root).as_posix())
            if rel in EXCLUDE or p.name == "voices.json":
                continue
            if part == "Packs" and (p.parent.name not in ROLES or p.parent.parent != item):
                continue
            if p.suffix == ".frames" and part != "Idles":
                raise ValueError(p)
            yield rel, p
    for role in ROLES:
        # Retain import compatibility without copying dialogue or recording paths.
        yield f"Packs/{role}/voices.json", json.dumps(
            {"version": 1, "speaker": role, "items": []}, ensure_ascii=False, separators=(",", ":")).encode()

def chunks(item):
    if isinstance(item, bytes):
        yield item
    else:
        with item.open("rb") as src:
            while data := src.read(1024 * 1024):
                yield data

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("resources", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.exists() or args.output.suffix != ".eridupack":
        parser.error("Use a new .eridupack file")
    root = args.resources.resolve(strict=True)
    files = sorted(payloads(root))
    paths = {p for p,_ in files}
    if len(paths) != len(files) or not all(f"Packs/{role}/character.json" in paths for role in ROLES):
        raise ValueError("Unexpected roster or duplicate files")
    if sum(p.endswith(".frames") for p in paths) != 20:
        raise ValueError("Expected 20 idle sequences")
    manifest = []
    for name, src in files:
        h, size = sha256(), 0
        for data in chunks(src):
            size += len(data)
            h.update(data)
        if not 0 < size < 536870912:
            raise ValueError(name)
        manifest.append({"path": name, "size": size, "digest": h.hexdigest()})
    header = json.dumps(manifest, ensure_ascii=False, separators=(",", ":")).encode()
    args.output.parent.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=args.output.parent) as scratch:
        stage = Path(scratch) / "cast.tmp"
        total = sha256()
        with stage.open("xb") as dst:
            def write(data):
                total.update(data)
                dst.write(data)
            write(b"NECAST01" + struct.pack(">I", len(header)) + header)
            for record, (_, src) in zip(manifest, files):
                check = sha256()
                for data in chunks(src):
                    write(data)
                    check.update(data)
                if record["digest"] != check.hexdigest():
                    raise ValueError("An input changed during packaging")
        if stage.stat().st_size >= 2**31:
            raise ValueError("Asset exceeds this format's file limit")
        os.link(stage, args.output)
    print("Files", len(manifest), "bytes", args.output.stat().st_size)
    print("Manifest", sha256(header).hexdigest())
    print(total.hexdigest(), args.output.name)

if __name__ == "__main__":
    main()
