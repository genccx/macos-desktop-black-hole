#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$project_dir/AppResources/Info.plist")"
app_path="$project_dir/dist/桌面黑洞.app"
archive_path="$project_dir/dist/桌面黑洞-v${version}-macos.zip"

"$project_dir/scripts/build_app.sh"
ditto -c -k --sequesterRsrc --keepParent "$app_path" "$archive_path"

echo "$archive_path"
