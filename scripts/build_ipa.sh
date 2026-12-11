#!/usr/bin/env bash
# Build DigarDog IPA for App Store (requires macOS + Xcode + Apple Developer).
# Usage:
#   export APPLE_TEAM_ID=XXXXXXXXXX
#   ./scripts/build_ipa.sh
set -euo pipefail
cd "$(dirname "$0")/.."

TEAM_ID="${APPLE_TEAM_ID:-${DEVELOPMENT_TEAM:-}}"
if [[ -z "$TEAM_ID" ]]; then
  echo "Set APPLE_TEAM_ID (10-char Team ID from developer.apple.com)."
  exit 1
fi

# Patch ExportOptions team
EXPORT_PLIST=ios/ExportOptions.plist
/usr/libexec/PlistBuddy -c "Set :teamID $TEAM_ID" "$EXPORT_PLIST" 2>/dev/null \
  || sed -i '' "s/YOUR_APPLE_TEAM_ID/$TEAM_ID/g" "$EXPORT_PLIST"

flutter pub get
cd ios
pod install
cd ..

flutter build ipa \
  --release \
  --build-name=1.0.0 \
  --build-number=1 \
  --export-options-plist=ios/ExportOptions.plist

echo ""
echo "IPA: build/ios/ipa/*.ipa"
ls -la build/ios/ipa/ 2>/dev/null || true
