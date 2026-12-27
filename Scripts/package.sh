#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
if [[ -n "${1:-}" && "$1" != "v$version" ]]; then
  echo "Expected tag v$version, got $1" >&2
  exit 1
fi
Scripts/build.sh --arch arm64
cd dist
arch="$(lipo -archs PaperTree.app/Contents/MacOS/PaperTree)"
if [[ "$arch" != arm64 ]]; then
  echo "Release packaging requires Apple Silicon. Found $arch." >&2
  exit 1
fi
archive="PaperTree-$version-macOS-arm64.zip"
ditto -c -k --keepParent --norsrc PaperTree.app "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
check="$(mktemp -d)"
trap 'rm -rf "$check"' EXIT
ditto -x -k "$archive" "$check"
codesign --verify --strict --deep "$check/PaperTree.app"
test -x "$check/PaperTree.app/Contents/MacOS/PaperTree"
shasum -a 256 -c "$archive.sha256"
