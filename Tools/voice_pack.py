"""Build an independent, reviewed bilingual voice library using Apple's AAC encoder."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import tempfile

ROLES = ("星见雅", "仪玄", "叶瞬光", "大挽昼", "中挽昼", "小挽昼", "千夏", "蕾米埃尔")
CUES = ("VoiceVariants.json", "MotionVoiceCues.json", "TrioVoiceCues.json")


def read_file(parent, relative):
    file = parent / relative
    if (file.resolve(strict=True) != file or parent not in file.parents or not file.is_file()
            or file.stat().st_size > 24 * 1024 * 1024):
        raise ValueError("Expected a regular file under the specified library")
    return file


def inventory(resources, recordings, workspace):
    files = {}
    jobs = []
    for name in CUES:
        files[name] = read_file(resources, name)
    for actor in ROLES:
        index = f"Packs/{actor}/voices.json"
        files[index] = read_file(resources, index)
        data = json.loads(files[index].read_bytes())
        if data["version"] != 1 or not data["items"]:
            raise ValueError(actor)
        (workspace / "Audio" / actor).mkdir(parents=True, exist_ok=True)
        for item in data["items"]:
            if not re.fullmatch("[a-f0-9]{24}", item["id"]):
                raise ValueError("Unexpected event ID")
            for locale in ("zh", "ja"):
                if not item.get(locale):
                    continue
                relative = Path(item[locale]["path"])
                if relative.is_absolute() or ".." in relative.parts or relative.suffix.lower() != ".wav":
                    raise ValueError("Expected a relative WAV path")
                src = read_file(recordings, relative)
                name = f"Audio/{actor}/{item['id']}-{locale}.m4a"
                if name in files:
                    raise ValueError("Duplicate audio ID")
                files[name] = workspace / name
                jobs.append([str(src), str(files[name])])
    return files, jobs


def atoms(data, start, end):
    while start < end:
        size, kind = struct.unpack_from(">I4s", data, start)
        if size < 8 or start + size > end:
            raise ValueError("Unexpected M4A atom")
        yield kind, start, size
        start += size


def compact(data):
    # Core Audio reserves ~60 KB per file for tags. Remove only the empty top-level
    # padding before the audio and rebase each stco offset, leaving AAC bytes intact.
    layout = list(atoms(data, 0, len(data)))
    if [a[0] for a in layout] != [b"ftyp", b"moov", b"free", b"mdat"]:
        return data
    _, free, size = layout[2]
    meta = bytearray(data[:free])
    tables = 0

    def adjust(start, end):
        nonlocal tables
        for tag, pos, length in atoms(meta, start, end):
            if tag in (b"moov", b"trak", b"mdia", b"minf", b"stbl"):
                adjust(pos + 8, pos + length)
            if tag in (b"mvhd", b"tkhd", b"mdhd"):
                count = 16 if meta[pos + 8] else 8
                meta[pos + 12:pos + 12 + count] = bytes(count)
            if tag == b"co64":
                raise ValueError("Unexpected 64-bit offsets")
            if tag == b"stco":
                count = struct.unpack_from(">I", meta, pos + 12)[0]
                if not count or 16 + 4 * count != length:
                    raise ValueError("Invalid chunk table")
                for i in range(pos + 16, pos + length, 4):
                    old = struct.unpack_from(">I", meta, i)[0]
                    if not free + size + 8 <= old < len(data):
                        raise ValueError("Invalid chunk offset")
                    struct.pack_into(">I", meta, i, old - size)
                tables += 1

    adjust(0, free)
    if tables != 1:
        raise ValueError("Expected one audio track")
    return bytes(meta) + data[free + size:]


def build(files, output):
    output.parent.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as scratch:
        body = Path(scratch) / "voice.data"
        manifest = []
        with body.open("xb") as dest:
            for name, src in sorted(files.items()):
                if not src.is_file() or src.is_symlink():
                    raise ValueError(name)
                data = src.read_bytes()
                if name.endswith(".m4a"):
                    data = compact(data)
                if not 0 < len(data) < 24 * 1024 * 1024:
                    raise ValueError(name)
                manifest.append({"path": name, "size": len(data), "digest": sha256(data).hexdigest()})
                dest.write(data)
        header = json.dumps(manifest, ensure_ascii=False, separators=(",", ":")).encode()
        if len(header) > 4194304 or body.stat().st_size + 12 + len(header) >= 2**31:
            raise ValueError("Pack exceeds this format's size limit")
        bundle = Path(scratch) / "voice.tmp"
        start = b"NEVOIC01" + struct.pack(">I", len(header)) + header
        total = sha256(start)
        with bundle.open("xb") as dest, body.open("rb") as source:
            dest.write(start)
            while chunk := source.read(1024 * 1024):
                dest.write(chunk)
                total.update(chunk)
        os.link(bundle, output)
    print("Files", len(manifest), "bytes", output.stat().st_size)
    print("Manifest", sha256(header).hexdigest())
    print(total.hexdigest(), output.name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("resources", type=Path)
    parser.add_argument("recordings", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.exists() or args.output.suffix != ".eriduvoice":
        parser.error("Choose a new .eriduvoice file")
    with tempfile.TemporaryDirectory() as scratch:
        workspace = Path(scratch)
        files, jobs = inventory(args.resources.resolve(strict=True), args.recordings.resolve(strict=True), workspace)
        records = workspace / "jobs.json"
        records.write_text(json.dumps(jobs), encoding="utf-8")
        binary = workspace / "VoiceEncode"
        subprocess.run(["xcrun", "swiftc", "-O", "-swift-version", "5",
                        Path(__file__).with_name("VoiceEncode.swift"), "-o", binary], check=True)
        subprocess.run([binary, records], check=True)
        build(files, args.output)


if __name__ == "__main__":
    main()
