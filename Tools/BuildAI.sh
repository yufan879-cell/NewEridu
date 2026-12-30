#!/bin/zsh
set -eu
cd "${0:A:h:h}"
d=Resources/AI/Engine
mkdir -p .build
tmp="$(mktemp -d "$PWD/.build/ggops-XXXXXXXX")"
trap 'rm -f "$tmp/ggops.dylib" "$tmp/voiceops.dylib"; rmdir "$tmp"' EXIT
xcrun clang++ -std=c++17 -O3 -ffast-math -arch arm64 -mcpu=apple-m2 -mmacosx-version-min=14.0 -dynamiclib -framework Accelerate "$d/ggops.cpp" -install_name @loader_path/ggops.dylib -o "$tmp/ggops.dylib"
codesign --force --sign - "$tmp/ggops.dylib"
mv -f "$tmp/ggops.dylib" "$d/ggops.dylib"
# Speech uses explicit NEON intrinsics and float accumulation. Keep IEEE
# handling of inf/NaN for attention and the fallback checks.
xcrun clang++ -std=c++17 -O3 -fno-math-errno -arch arm64 -mcpu=apple-m1 -mmacosx-version-min=14.0 \
  -dynamiclib -framework Accelerate "$d/voiceops.cpp" -install_name @loader_path/voiceops.dylib -o "$tmp/voiceops.dylib"
codesign --force --sign - "$tmp/voiceops.dylib"
mv -f "$tmp/voiceops.dylib" "$d/voiceops.dylib"
