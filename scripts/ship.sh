#!/bin/zsh
# Archive and upload a new build to TestFlight. Build number = timestamp, so it always increments.
set -euo pipefail
cd "$(dirname "$0")/.."

BUILD=$(date +%Y%m%d%H%M)

# Headless signing via an App Store Connect API key (Admin role). Settings live outside the repo.
[[ -f ~/.appstoreconnect/config ]] && source ~/.appstoreconnect/config
AUTH=()
if [[ -n "${ASC_KEY_ID:-}" ]]; then
  [[ -n "${ASC_ISSUER_ID:-}" ]] || { echo "Set ASC_ISSUER_ID in ~/.appstoreconnect/config"; exit 1; }
  AUTH=(-authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" -authenticationKeyPath "$ASC_KEY_PATH")
fi
xcodegen generate >/dev/null
rm -rf build/Lact8.xcarchive build/export

xcodebuild archive \
  -project Lact8.xcodeproj -scheme Lact8 -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/Lact8.xcarchive \
  -allowProvisioningUpdates "${AUTH[@]}" \
  CURRENT_PROJECT_VERSION="$BUILD" | tail -5

test -d build/Lact8.xcarchive || { echo "Archive failed"; exit 1; }

xcodebuild -exportArchive \
  -archivePath build/Lact8.xcarchive \
  -exportOptionsPlist scripts/ExportOptions.plist \
  -exportPath build/export \
  -allowProvisioningUpdates "${AUTH[@]}"

echo "Uploaded build $BUILD — it appears in TestFlight after processing (~5–15 min)."
