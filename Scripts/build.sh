#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
Scripts/swiftpm.sh build -c release "$@"
target="dist/PaperTree.app"
mkdir -p "$target/Contents/"{MacOS,Resources}
# Replace the executable without truncating the image of a running app.
cp .build/release/PaperTree "$target/Contents/MacOS/PaperTree.new"
mv -f "$target/Contents/MacOS/PaperTree.new" "$target/Contents/MacOS/PaperTree"
cp Resources/Info.plist "$target/Contents/"
cp -R Resources/Web "$target/Contents/Resources/"
cp LICENSE "$target/Contents/Resources/"
cp Resources/PaperTree.icns "$target/Contents/Resources/"
codesign --force --sign - "$target"
codesign --verify --strict "$target"
echo "Built $PWD/$target"
