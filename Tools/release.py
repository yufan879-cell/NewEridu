"""Package the reviewed community source and a locally built .app (macOS)."""
from hashlib import sha256
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile
import os
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
app = Path("dist/新艾利都值班室社区版.app")
info = plistlib.loads(Path("Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
binary = app / "Contents/MacOS/Eridu"
arch = subprocess.check_output(["lipo", "-archs", binary], text=True).strip()
if arch not in {"arm64", "x86_64"}:
    raise SystemExit("Expected a single architecture")
subprocess.run(["codesign", "--verify", "--strict", "--deep", app], check=True)
if (app / "Contents/Info.plist").read_bytes() != Path("Info.plist").read_bytes():
    raise SystemExit("Rebuild before packaging")

# Never copy the entire working directory, Resources folder, or build output.
sample = [Path("Resources/Packs/值班猫") / name for name in
          ("character.json", "portrait.png", "rig.json", "voices.json")]
art = [Path("Resources/Eridu.icns"), *sample]
fixed = [
    ".github/FUNDING.yml", ".gitignore", ".swift-format", "LICENSE", "README.md",
    "CONTRIBUTING.md", "Package.swift", "Info.plist", "build.command",
    "Docs/home.png", "Docs/development.md", "Docs/characters.md",
    "Tools/cast_pack.py", "Tools/voice_pack.py", "Tools/VoiceEncode.swift", "Tools/BuildAI.sh", "Tools/Install.swift", "Tools/icon.swift", "Tools/release.py",
    "Tools/Idle/README.md", "Tools/Idle/Raster.cpp", "Tools/Idle/build-renderer.zsh",
    "Tests/cast.sh", "Tests/voices.sh", "Tests/run.sh", "Resources/AI/Engine/weights.json",
]
sources = [Path(name) for name in fixed] + art
for pattern in ("Sources/Eridu/*.swift", "Tests/*.swift", "Tools/Idle/*.py",
                "Resources/AI/Engine/*.cpp", "Resources/AI/Engine/*.py"):
    sources.extend(Path(".").glob(pattern))

contents = app / "Contents"
expected = {contents / "Info.plist", binary, contents / "_CodeSignature/CodeResources",
            contents / "Resources/LICENSE", *(contents / f for f in art)}
if {f for f in app.rglob("*") if not f.is_dir() or f.is_symlink()} != expected:
    raise SystemExit("Unexpected app contents")
for file in art:
    if file.read_bytes() != (contents / file).read_bytes():
        raise SystemExit(f"Rebuild to refresh {file}")
if (contents / "Resources/LICENSE").read_bytes() != Path("LICENSE").read_bytes():
    raise SystemExit("Rebuild to refresh LICENSE")
for file in [*sources, *expected]:
    if not file.is_file() or file.resolve() != ROOT / file:
        raise SystemExit(f"Missing or linked file: {file}")

out = Path(tempfile.mkdtemp(prefix=f"NewEridu-{version}-", dir="dist"))
archives = []

def create(name, entries):
    target = out / f"NewEridu-{version}-{name}.zip"
    with ZipFile(target, "x", ZIP_DEFLATED, compresslevel=9) as archive:
        for local, stored in sorted(entries):
            archive.write(local, str(stored))
    with ZipFile(target) as archive:
        if archive.testzip() is not None or len(set(archive.namelist())) != len(entries):
            raise SystemExit("Archive verification failed")
    archives.append(target)

create("source", [(f, Path("NewEridu") / f) for f in sources])
create(f"macOS-{arch}", [(f, f.relative_to(app.parent)) for f in expected])
(out / "SHA256SUMS.txt").write_text(
    "".join(f"{sha256(f.read_bytes()).hexdigest()}  {f.name}\n" for f in archives), encoding="utf-8")
print(out)
