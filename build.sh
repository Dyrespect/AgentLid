#!/bin/bash
# Build AgentLid.app (Direct or Mac App Store + AgentLid Helper.app), run checks, generate AppIcon.icns, and code-sign.
#   ./build.sh                                                          # Direct GitHub edition (ad-hoc signed)
#   APP_STORE=1 ./build.sh                                              # Mac App Store sandboxed edition + AgentLid Helper.app
#   UNIVERSAL=1 SIGN_ID="Developer ID Application: ..." ./build.sh      # Direct universal release build
#   APP_STORE=1 UNIVERSAL=1 SIGN_ID="3rd Party Mac Developer Application: ..." \
#     INSTALLER_SIGN_ID="3rd Party Mac Developer Installer: ..." \
#     HELPER_SIGN_ID="Developer ID Application: ..." ./build.sh         # Full App Store .pkg + signed Helper
set -euo pipefail
cd "$(dirname "$0")"
HERE="$(pwd)"
OUT="$HERE/build"
VERSION="${VERSION:-1.0.0}"
BUILD="$(date +%Y%m%d%H%M)"
IS_MAS="${APP_STORE:-0}"

if [ -d "/Applications/Xcode.app/Contents/Developer" ] && [ -z "${DEVELOPER_DIR:-}" ]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/agentlid-clang-cache}"
export SWIFTPM_MODULECACHE_OVERRIDE="${SWIFTPM_MODULECACHE_OVERRIDE:-/tmp/agentlid-swiftpm-cache}"

SWIFT_COMMON=(--disable-sandbox -Xcc -fmodules-cache-path="$CLANG_MODULE_CACHE_PATH" -c release)
if [ "${UNIVERSAL:-0}" = "1" ]; then
  SWIFT_ARCH=(--arch arm64 --arch x86_64)
else
  SWIFT_ARCH=()
fi

make_icns() {
  local icon_png="$1"
  local dst_icns="$2"
  local set_dir="$OUT/AppIcon.iconset"
  rm -rf "$set_dir" && mkdir -p "$set_dir"
  for s in 16 32 128 256 512; do
    sips -z "$s" "$s" "$icon_png" --out "$set_dir/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z "$d" "$d" "$icon_png" --out "$set_dir/icon_${s}x${s}@2x.png" >/dev/null
  done
  if ! iconutil -c icns "$set_dir" -o "$dst_icns" 2>/dev/null; then
    python3 - "$set_dir" "$dst_icns" <<'PY'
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
  rm -rf "$set_dir"
}

echo "== 1. Running AgentLidChecks"
swift run "${SWIFT_COMMON[@]}" AgentLidChecks

if [ "$IS_MAS" = "1" ]; then
  APP="$OUT/AgentLid-AppStore.app"
  HELPER_APP="$OUT/AgentLid Helper.app"
  ENT="$HERE/Entitlements/AgentLid-AppStore.entitlements"

  echo "== 2. Building Mac App Store Edition (Sandboxed, -DAPP_STORE)"
  swift build "${SWIFT_COMMON[@]}" ${SWIFT_ARCH[@]+"${SWIFT_ARCH[@]}"} --scratch-path .build-appstore -Xswiftc -DAPP_STORE --product AgentLid
  MAS_BIN="$(swift build --disable-sandbox --scratch-path .build-appstore -c release ${SWIFT_ARCH[@]+"${SWIFT_ARCH[@]}"} --show-bin-path)/AgentLid"

  echo "== 3. Auditing App Store binary (zero privileged strings)"
  if strings "$MAS_BIN" | grep -E "osascript|/etc/sudoers\.d/agentlid|with administrator privileges" >/dev/null; then
    echo "ERROR: Privileged command string leaked into App Store binary!" >&2
    exit 1
  fi
  echo "ok   — App Store binary is 100% free of privileged shell/osascript strings"

  echo "== 4. Bundling AgentLid-AppStore.app"
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  cp "$MAS_BIN" "$APP/Contents/MacOS/AgentLid"
  sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Info.plist > "$APP/Contents/Info.plist"
  printf 'APPL????' > "$APP/Contents/PkgInfo"
  make_icns "$HERE/assets/icon-1024.png" "$APP/Contents/Resources/AppIcon.icns"

  echo "== 5. Signing App Store bundle (${SIGN_ID:-ad-hoc} + App Sandbox entitlements)"
  if [ -n "${SIGN_ID:-}" ] && [ "${SIGN_ID}" != "-" ]; then
    codesign --force --deep --options runtime --timestamp --entitlements "$ENT" --sign "$SIGN_ID" --identifier com.agentlid.app "$APP"
  else
    codesign --force --deep --entitlements "$ENT" --sign - --identifier com.agentlid.app "$APP"
  fi
  codesign --verify --strict --verbose=1 "$APP"

  if [ -n "${INSTALLER_SIGN_ID:-}" ]; then
    PKG="$OUT/AgentLid-AppStore-$VERSION.pkg"
    echo "== 5b. Creating Mac App Store Installer Package ($PKG)"
    productbuild --component "$APP" /Applications --sign "$INSTALLER_SIGN_ID" "$PKG"
  fi

  echo "== 6. Building Companion AgentLid Helper.app"
  swift build "${SWIFT_COMMON[@]}" ${SWIFT_ARCH[@]+"${SWIFT_ARCH[@]}"} --product AgentLidHelper
  HELPER_BIN="$(swift build --disable-sandbox -c release ${SWIFT_ARCH[@]+"${SWIFT_ARCH[@]}"} --show-bin-path)/AgentLidHelper"

  rm -rf "$HELPER_APP"
  mkdir -p "$HELPER_APP/Contents/MacOS" "$HELPER_APP/Contents/Resources"
  cp "$HELPER_BIN" "$HELPER_APP/Contents/MacOS/AgentLidHelper"
  sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Info-Helper.plist > "$HELPER_APP/Contents/Info.plist"
  printf 'APPL????' > "$HELPER_APP/Contents/PkgInfo"
  make_icns "$HERE/assets/icon-1024.png" "$HELPER_APP/Contents/Resources/AppIcon.icns"

  H_SIGN="${HELPER_SIGN_ID:-${SIGN_ID:-}}"
  echo "== 7. Signing AgentLid Helper.app (${H_SIGN:-ad-hoc})"
  if [ -n "$H_SIGN" ] && [ "$H_SIGN" != "-" ]; then
    codesign --force --deep --options runtime --timestamp --sign "$H_SIGN" --identifier com.agentlid.helper "$HELPER_APP"
  else
    codesign --force --deep --sign - --identifier com.agentlid.helper "$HELPER_APP"
  fi
  codesign --verify --strict --verbose=1 "$HELPER_APP"

  echo "Done (App Store + Helper):"
  echo "  $APP"
  echo "  $HELPER_APP"
else
  APP="$OUT/AgentLid.app"

  echo "== 2. Building Direct Release"
  swift build "${SWIFT_COMMON[@]}" ${SWIFT_ARCH[@]+"${SWIFT_ARCH[@]}"} --product AgentLid
  BIN="$(swift build --disable-sandbox -c release ${SWIFT_ARCH[@]+"${SWIFT_ARCH[@]}"} --show-bin-path)/AgentLid"

  echo "== 3. Bundling AgentLid.app"
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  cp "$BIN" "$APP/Contents/MacOS/AgentLid"
  sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Info.plist > "$APP/Contents/Info.plist"
  printf 'APPL????' > "$APP/Contents/PkgInfo"

  echo "== 4. Generating AppIcon.icns"
  make_icns "$HERE/assets/icon-1024.png" "$APP/Contents/Resources/AppIcon.icns"

  echo "== 5. Signing (${SIGN_ID:-ad-hoc})"
  if [ -n "${SIGN_ID:-}" ] && [ "${SIGN_ID}" != "-" ]; then
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" --identifier com.agentlid.app "$APP"
  else
    codesign --force --deep --sign - --identifier com.agentlid.app "$APP"
  fi
  codesign --verify --strict --verbose=1 "$APP"

  echo "Done: $APP"
fi
