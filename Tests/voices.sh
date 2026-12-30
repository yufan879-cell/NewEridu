#!/bin/bash
# Only isolated sessions. Decode samples without sending any output to the speakers.
set -euo pipefail
if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo 'Usage: ./Tests/voices.sh <voice.eriduvoice> <cast.eridupack> [<path-to-community.app>]' >&2
    exit 2
fi
voice="$1"
cast="$2"
app="${3:-$(dirname "$0")/../dist/新艾利都值班室社区版.app}"
bin="$app/Contents/MacOS/Eridu"
codesign --verify --deep --strict "$app"
[[ -f "$voice" && -f "$cast" && -x "$bin" ]]
base="$(getconf DARWIN_USER_TEMP_DIR)"
function verify_libraries() (
    export ERIDU_TEST_SESSION="$(uuidgen)"
    work="${base%/}/Eridu-QA-$ERIDU_TEST_SESSION"
    mkdir -m 700 "$work"
    trap 'rm -r "$work"' EXIT
    for mode in "$1" restored; do
        echo "Checking $mode"
        "$bin" --audit --system-check --voice-pack-check "$voice" "$cast" "$mode"
    done
    [[ "$(find "$work/VoiceLibraries" -type f -name '*.m4a' | wc -l)" -eq 14968 ]]
    [[ "$(find "$work/CastLibraries" -type f -name '*.frames' | wc -l)" -eq 20 ]]
)
verify_libraries voice-first
verify_libraries cast-first
