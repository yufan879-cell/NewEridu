#!/bin/zsh
set -eu
cd "${0:A:h:h:h}"
mkdir -p .build/Idle21
PNG="${LIBPNG_PREFIX:-/opt/homebrew/opt/libpng}"
tmp="$(mktemp .build/Idle21/cel-XXXXXXXX)"
xcrun clang++ -std=c++17 -O3 -ffast-math -I"$PNG/include" -L"$PNG/lib" -lpng -dynamiclib Tools/Idle/Raster.cpp -o "$tmp"
mv "$tmp" .build/Idle21/Raster.dylib
