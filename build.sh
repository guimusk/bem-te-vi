#!/bin/bash
# Builds Bem-te-vi and assembles "dist/Bem-te-vi.app".
#
# Usage:
#   ./build.sh          Release build
#   ./build.sh debug    "dist/Bem-te-vi (debug).app", a separate app that also has the demo screens
#
# Set JOBS to use fewer cores: JOBS=2 ./build.sh
set -euo pipefail
cd "$(dirname "$0")"

mode="${1:-release}"
jobs="${JOBS:-4}"
app="dist/Bem-te-vi.app"
[ "$mode" = release ] || app="dist/Bem-te-vi (debug).app"

swift build -c "$mode" -j "$jobs" --product BemTeVi

# The icon comes from the same drawing as the app's bird, so it is made again when the drawing changes.
icon=.build/AppIcon.icns
if [ ! -f "$icon" ] || [ -n "$(find Sources/BirdKit Sources/birdtool -name '*.swift' -newer "$icon")" ]; then
  swift run -c "$mode" -j "$jobs" birdtool icon .build/AppIcon.iconset
  iconutil -c icns .build/AppIcon.iconset -o "$icon"
fi

# Assembled aside and swapped at the end, so there is never half an app in dist/.
new=.build/new.app
rm -rf "$new"
mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources" dist
cp "$(swift build -c "$mode" --show-bin-path)/BemTeVi" "$new/Contents/MacOS/"
# Without the names only a debugger uses, the app is less than half the size.
[ "$mode" != release ] || strip -rSTx "$new/Contents/MacOS/BemTeVi"
cp Resources/Info.plist "$new/Contents/"
cp Resources/*.caf Resources/*.svg "$icon" "$new/Contents/Resources/"
# Without its tests: only what goes to Claude Code when the person turns it on.
for part in .claude-plugin hooks; do
  mkdir -p "$new/Contents/Resources/claude-extension"
  cp -R "Resources/claude-extension/$part" "$new/Contents/Resources/claude-extension/"
done
if [ "$mode" != release ]; then
  plutil -replace CFBundleIdentifier -string io.github.guimusk.bem-te-vi.debug "$new/Contents/Info.plist"
fi

# Signed for this Mac only, without a developer account. With the hardened runtime, macOS refuses
# code injected at launch, which could read the GitHub token from the app's memory.
codesign --force --options runtime --sign - "$new"
rm -rf "$app"
mv "$new" "$app"

echo "Built: $app"
echo "Open it with: open \"$app\""
