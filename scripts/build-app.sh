#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
configuration="${1:-release}"
build_dir="$project_dir/.build"
app_dir="$project_dir/dist/Menu Scores.app"

cd "$project_dir"
# Command Line Tools ship newer SDKs whose SwiftUI macros need Xcode; fall back to the macOS 26 SDK.
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p)" == *CommandLineTools* ]]; then
  sdk=(/Library/Developer/CommandLineTools/SDKs/MacOSX26.*.sdk(N))
  (( ${#sdk} )) && export SDKROOT="${sdk[-1]}"
fi
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$project_dir/Resources/Info.plist")"
swift build -c "$configuration"
binary_path="$(swift build -c "$configuration" --show-bin-path)/MenuScores"

mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$binary_path" "$app_dir/Contents/MacOS/MenuScores"
cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"
cp "$project_dir/Resources/AppIcon.icns" "$app_dir/Contents/Resources/AppIcon.icns"
xattr -cr "$app_dir"
codesign --force --deep --sign - "$app_dir"
zip_path="$project_dir/dist/Menu-Scores-$version.zip"
rm -f "$zip_path"
ditto -c -k --norsrc --noextattr --keepParent "$app_dir" "$zip_path"
echo "$app_dir"
echo "$zip_path"
