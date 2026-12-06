#!/bin/bash
# Build, sign with Apple Developer ID, notarize, staple, and zip AgentLid.app for public distribution.
#
# Prerequisites (one-time):
#   1. Install your "Developer ID Application" certificate in Keychain.
#   2. Save notarytool credentials once:
#        xcrun notarytool store-credentials "AgentLidNotary" \
#          --apple-id "you@example.com" --team-id "YOUR_TEAM_ID" --password "app-specific-password"
#
# Usage:
#   SIGN_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE="AgentLidNotary" VERSION="1.0.0" ./scripts/notarize.sh
set -euo pipefail
cd "$(dirname "$0")/.."

: "${SIGN_ID:?Set SIGN_ID to your Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your xcrun notarytool keychain profile name}"
VERSION="${VERSION:-1.0.0}"

UNIVERSAL=1 VERSION="$VERSION" SIGN_ID="$SIGN_ID" ./build.sh

APP="build/AgentLid.app"
ZIP="build/AgentLid-${VERSION}-macOS.zip"

echo "== Zipping for Apple notarization"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "== Submitting to Apple Notary Service"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait

echo "== Stapling notarization ticket"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

echo "== Re-zipping stapled release archive"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "Release artifact ready: $ZIP"
