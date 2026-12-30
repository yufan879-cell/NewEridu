#!/bin/bash
# Run the app's core logic with a fresh profile and synthetic media only.
set -euo pipefail
cd "$(dirname "$0")/.."
# Foundation uses the Darwin per-user temporary directory even when TMPDIR
# is overridden. Match the application's isolated --audit session exactly.
export ERIDU_TEST_SESSION="$(uuidgen)"
base="$(getconf DARWIN_USER_TEMP_DIR)"
work="${base%/}/Eridu-QA-$ERIDU_TEST_SESSION"
mkdir -m 700 "$work"
trap 'rm -r "$work"' EXIT
export TMPDIR="$work/"
export CLANG_MODULE_CACHE_PATH="$work/Modules"

sources=()
for file in Sources/Eridu/*.swift; do
    if [[ "${file##*/}" != EntryPoint.swift ]]; then
        sources+=("$file")
    fi
done

echo '正在编译桌宠测试…'
xcrun --sdk macosx swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
    -module-cache-path "$CLANG_MODULE_CACHE_PATH" -parse-as-library \
    -whole-module-optimization -Onone -module-name NewEriduTests \
    "${sources[@]}" Tests/*.swift -o "$work/checks"
"$work/checks" --audit --system-check
