#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
app_path="$project_dir/dist/桌面黑洞.app"
executable_path="$app_path/Contents/MacOS/BlackHole"

# A normal `open` reuses an existing background instance. Stop it so a rebuilt
# binary always creates a fresh status item and control window.
pkill -TERM -f "$executable_path" 2>/dev/null || true
open -n "$app_path"

echo "桌面黑洞已启动：$app_path"
