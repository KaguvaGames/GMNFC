#!/bin/bash
# Builds libGMNFC.dylib (macOS, arm64 + x86_64) and GMNFC.xcframework (iOS device + simulator, packed as
# iOSSourceFromMac/GMNFC.zip). Run on a Mac:  bash tools/mac/build_native.sh [mac|ios|all]
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; export PATH="$HOME/tools/bin:/opt/homebrew/bin:$PATH"
WHAT="${1:-all}"
E="$ROOT/source/GMNFC_gml/extensions/GMNFC/source"; cd "$E" || exit 1
mkdir -p out
if [ "$WHAT" != ios ]; then
    echo "== macOS dylib"
    (cmake --preset macos-release > out/mac.log 2>&1 && cmake --build --preset macos-release >> out/mac.log 2>&1) \
        || { echo "DYLIB BUILD FAILED"; grep -E "error" out/mac.log | head -20; tail -10 out/mac.log; exit 1; }
    grep -E "warning:" out/mac.log | sort -u | head
    D="$E/../libGMNFC.dylib"; lipo -info "$D"; otool -L "$D" | grep -E "PCSC|CoreNFC"
    vtool -show-build "$D" 2>/dev/null | grep -E "minos|platform" | sort -u
    strings "$D" | grep -E "/Users/|/home/" && echo "USER PATH IN DYLIB" || echo "no user paths"
fi
if [ "$WHAT" != mac ]; then
    echo "== iOS xcframework"
    perl "$ROOT/tools/mac/patch_ios_min.pl" cmake/apple_mobile/extgen_xcframework_package.cmake || exit 1
    P=$(cmake --list-presets | grep -oE "ios-xcframework(-native|-objc)?-release" | head -1)
    (cmake --preset "$P" > out/ios.log 2>&1 && cmake --build "out/build/$P" --config Release --target package_ios_xcframework >> out/ios.log 2>&1) \
        || { echo "XCFRAMEWORK BUILD FAILED"; grep -E "error" out/ios.log | head -20; tail -5 out/ios.log; exit 1; }
    grep -E "warning:" out/ios.log | grep -v "has no symbols" | sort -u | head
    Z="$E/../iOSSourceFromMac/GMNFC.zip"; ls -l "$Z"; unzip -l "$Z" | tail -12
fi
