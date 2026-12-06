#!/bin/bash
# Build AgentLid.app, run automated checks, generate AppIcon.icns, and code-sign.
#   ./build.sh                                          # local build (ad-hoc signed)
#   UNIVERSAL=1 SIGN_ID="Developer ID Application: ..." ./build.sh  # universal release build
set -euo pipefail
cd "$(dirname "$0")"
HERE="$(pwd)"
OUT="$HERE/build"
APP="$OUT/AgentLid.app"
VERSION="${VERSION:-1.0.0}"
BUILD="$(date +%Y%m%d%H%M)"

if [ -d "/Applications/Xcode.app/Contents/Developer" ] && [ -z "${DEVELOPER_DIR:-}" ]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/agentlid-clang-cache}"
export SWIFTPM_MODULECACHE_OVERRIDE="${SWIFTPM_MODULECACHE_OVERRIDE:-/tmp/agentlid-swiftpm-cache}"

echo "== 1. Building Release"
if [ "${UNIVERSAL:-0}" = "1" ]; then
  swift build --disable-sandbox -Xcc -fmodules-cache-path="$CLANG_MODULE_CACHE_PATH" -c release --arch arm64 --arch x86_64 --product AgentLid
  BIN="$(swift build --disable-sandbox -c release --arch arm64 --arch x86_64 --show-bin-path)/AgentLid"
else
  swift build --disable-sandbox -Xcc -fmodules-cache-path="$CLANG_MODULE_CACHE_PATH" -c release --product AgentLid
  BIN="$(swift build --disable-sandbox -c release --show-bin-path)/AgentLid"
fi

echo "== 2. Running AgentLidChecks"
swift run --disable-sandbox -Xcc -fmodules-cache-path="$CLANG_MODULE_CACHE_PATH" -c release AgentLidChecks

echo "== 3. Bundling AgentLid.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AgentLid"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "== 4. Generating AppIcon.icns"
ICON_PNG="$OUT/icon-1024.png"
swift -module-cache-path "$SWIFTPM_MODULECACHE_OVERRIDE" scripts/make-icon.swift "$HERE/assets/icon-master.png" "$ICON_PNG"
sips -z 512 512 "$ICON_PNG" --out "$HERE/assets/icon.png" >/dev/null
SET="$OUT/AppIcon.iconset"
rm -rf "$SET" && mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z "$s" "$s" "$ICON_PNG" --out "$SET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z "$d" "$d" "$ICON_PNG" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
if ! iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null; then
  python3 - "$SET" "$APP/Contents/Resources/AppIcon.icns" <<'PY'
import pathlib, struct, sys
src, dst = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
tags = [
    (b"icp4", "icon_16x16.png"),
    (b"ic11", "icon_16x16@2x.png"),
    (b"icp5", "icon_32x32.png"),
    (b"ic12", "icon_32x32@2x.png"),
    (b"ic07", "icon_128x128.png"),
    (b"ic13", "icon_128x128@2x.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic14", "icon_256x256@2x.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_512x512@2x.png"),
]
chunks = b"".join(t + struct.pack(">I", len(d) + 8) + d for t, f in tags for d in [(src / f).read_bytes()])
dst.write_bytes(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)
PY
fi
rm -rf "$SET" "$ICON_PNG"

echo "== 5. Signing (${SIGN_ID:-ad-hoc})"
if [ -n "${SIGN_ID:-}" ] && [ "${SIGN_ID}" != "-" ]; then
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" --identifier com.agentlid.app "$APP"
else
  codesign --force --deep --sign - --identifier com.agentlid.app "$APP"
fi
codesign --verify --strict --verbose=1 "$APP"

echo "Done: $APP"
