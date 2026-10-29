#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="${LFM_LLAMA_SOURCE:?Set LFM_LLAMA_SOURCE to a checkout of llama.cpp}"
EXPECTED_REVISION="8642541b255bfb5dc39cd351a178be09013a55d6"
if [ "$(git -C "$SOURCE" rev-parse HEAD)" != "$EXPECTED_REVISION" ]; then
  echo "Use the verified llama.cpp revision: $EXPECTED_REVISION" >&2
  exit 1
fi
BUILD_ROOT="${LFM_BUILD_ROOT:-$ROOT/.build/runtime}"
CM="${LFM_CMAKE:-cmake}"
NJ="${LFM_NINJA:-ninja}"
mkdir -p "$BUILD_ROOT" "$ROOT/Native"
for PLATFORM in iphoneos iphonesimulator; do
  BUILD="$BUILD_ROOT/$PLATFORM"
  "$CM" -S "$SOURCE" -B "$BUILD" -G Ninja -DCMAKE_MAKE_PROGRAM="$NJ" \
    -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$PLATFORM" -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON \
    -DGGML_BLAS=ON -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF \
    -DLLAMA_BUILD_COMMON=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF \
    -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_SERVER=OFF -DLLAMA_BUILD_MTMD=ON \
    -DLLAMA_SUBPROCESS=OFF -DMTMD_VIDEO=OFF
  "$CM" --build "$BUILD" --target mtmd --parallel 6
  FRAME="$BUILD/LFMRuntime.framework"
  mkdir -p "$FRAME/Headers" "$FRAME/Modules"
  find "$BUILD" -name '*.a' -print0 | xargs -0 /usr/bin/libtool -static -o "$FRAME/LFMRuntime"
  cp "$SOURCE/include/llama.h" "$SOURCE/tools/mtmd/mtmd.h" "$SOURCE/tools/mtmd/mtmd-helper.h" "$FRAME/Headers/"
  cp "$SOURCE"/ggml/include/*.h "$FRAME/Headers/"
  printf 'framework module LFMRuntime { umbrella "." export * }\n' > "$FRAME/Modules/module.modulemap"
  cat > "$FRAME/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.folog.LFMRuntime</string><key>CFBundleName</key><string>LFMRuntime</string><key>CFBundleExecutable</key><string>LFMRuntime</string><key>CFBundlePackageType</key><string>FMWK</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1.0</string><key>MinimumOSVersion</key><string>18.0</string></dict></plist>
PLIST
done
OUTPUT="$ROOT/Native/LFMRuntime.xcframework"
if [ -e "$OUTPUT" ]; then
  echo "Existing runtime retained; move it aside before rebuilding: $OUTPUT" >&2
  exit 1
fi
xcrun xcodebuild -create-xcframework -framework "$BUILD_ROOT/iphoneos/LFMRuntime.framework" \
  -framework "$BUILD_ROOT/iphonesimulator/LFMRuntime.framework" -output "$OUTPUT"
git -C "$SOURCE" rev-parse HEAD > "$ROOT/Native/llama-revision.txt"
cp "$SOURCE/LICENSE" "$ROOT/docs/LLAMA-LICENSE.txt"
cp "$SOURCE/LICENSE" "$ROOT/FoLog/Resources/LLAMA-LICENSE.txt"
