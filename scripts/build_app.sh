#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
cd "$project_dir"

export CLANG_MODULE_CACHE_PATH="$project_dir/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$project_dir/.build/ModuleCache"
export XDG_CACHE_HOME="$project_dir/.build/cache"
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$XDG_CACHE_HOME"

swift build -c release --arch arm64 --arch x86_64

app_dir="$project_dir/dist/桌面黑洞.app"
contents_dir="$app_dir/Contents"
mkdir -p "$contents_dir/MacOS" "$contents_dir/Resources"
cp "$project_dir/.build/apple/Products/Release/BlackHole" "$contents_dir/MacOS/BlackHole"
cp "$project_dir/AppResources/Info.plist" "$contents_dir/Info.plist"
cp "$project_dir/THIRD_PARTY_NOTICES.md" "$contents_dir/Resources/THIRD_PARTY_NOTICES.md"
chmod +x "$contents_dir/MacOS/BlackHole"
# Keep one stable designated requirement across local release builds. A default
# ad-hoc signature uses the binary CDHash as its identity, so macOS TCC treats
# every rebuild as a different app and silently disconnects Screen Recording
# permission from the new executable.
codesign \
    --force \
    --deep \
    --sign - \
    --requirements '=designated => identifier "local.codex.desktop-black-hole"' \
    "$app_dir"

echo "$app_dir"
