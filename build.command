#!/bin/zsh
# Build only the community app. Never bundle a local asset directory or model library.
set -euo pipefail
cd "${0:A:h}"
name="新艾利都值班室社区版.app"
mkdir -p .build dist
stage="$(mktemp -d "$PWD/.build/bundle-XXXXXXXX")"
app="$stage/$name"
res="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$res/Packs/值班猫"
flags=(-O)
if [[ "${1:-}" == debug ]]; then flags=(-Onone); fi
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
xcrun --sdk macosx swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
    -file-prefix-map "$PWD"=. -module-cache-path "$CLANG_MODULE_CACHE_PATH" -j 4 \
    "${flags[@]}" Sources/Eridu/*.swift -o "$app/Contents/MacOS/Eridu"
cp -X Info.plist "$app/Contents/Info.plist"
cp -X LICENSE Resources/Eridu.icns "$res/"
cp -X Resources/Packs/值班猫/{character.json,portrait.png,rig.json,voices.json} "$res/Packs/值班猫/"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
swift -module-cache-path "$CLANG_MODULE_CACHE_PATH" Tools/Install.swift "$app" "$PWD/dist/$name"
if [[ -d "$app" ]]; then mv "$app" "$PWD/.build/before-${stage:t}.app"; fi
rmdir "$stage"
codesign --verify --deep --strict "dist/$name"
echo "完成   dist/$name"
