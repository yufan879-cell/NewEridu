#!/bin/bash
# Integration checks run exclusively under a fresh Darwin temporary directory.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo 'Usage: ./Tests/cast.sh <file.eridupack> [<path-to-community.app>]' >&2
    exit 2
fi
pack="$1"
app="${2:-dist/新艾利都值班室社区版.app}"
bin="$app/Contents/MacOS/Eridu"
codesign --verify --deep --strict "$app"
[[ -f "$pack" && -x "$bin" ]]
base="$(getconf DARWIN_USER_TEMP_DIR)"
function verify_cast() (
    export ERIDU_TEST_SESSION="$(uuidgen)"
    work="${base%/}/Eridu-QA-$ERIDU_TEST_SESSION"
    mkdir -m 700 "$work"
    trap 'rm -r "$work"' EXIT
    "$bin" --audit --system-check "$1" "$pack"
    "$bin" --audit --system-check --startup-check --check-local-library
    /usr/bin/python3 -IB - "$work" <<'PY'
from pathlib import Path
import json, sys
storage = Path(sys.argv[1]).resolve()
room = json.loads((storage/"room.json").read_text())
assert len(set(room["order"])) == 9 and room["active"] == ["千夏"]
installed = Path((storage/"local-library.path").read_text()).resolve()
assert installed.parent == storage/"CastLibraries"
assert len(list(installed.parent.iterdir())) == 1
assert len(list((installed/"Idles").glob("*.frames"))) == 20
print("PASS 重新打开后仍有八位角色及值班猫，保留单份已安装的角色库")
PY
)
verify_cast --cast-open-check
verify_cast --cast-check
