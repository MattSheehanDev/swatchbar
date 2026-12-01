#!/usr/bin/env bash
# Usage: scripts/package.sh 1.2.0
# Builds a universal Swatchbar.app and produces build/Swatchbar.zip.
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/package.sh <version>, e.g. 1.2.0}"
ZIP="build/Swatchbar.zip"

UNIVERSAL=1 VERSION="$VERSION" ./scripts/bundle.sh

# ditto keeps the code signature and bundle metadata intact, unlike plain zip.
rm -f "$ZIP"
ditto -c -k --keepParent build/Swatchbar.app "$ZIP"

lipo -archs build/Swatchbar.app/Contents/MacOS/Swatchbar
codesign --verify --deep --strict build/Swatchbar.app
echo "Packaged $ZIP"
