#!/bin/bash
# Builds the Mac app as the real thing (Release, signed for development, with its iCloud pass) into build/dev,
# so it can be tried on this Mac against iCloud's DEVELOPMENT side.   Tools/dev-mac.sh
# Needs ASC_KEY_PATH, ASC_KEY_ID and ASC_ISSUER in the environment (kept privately, not in this repository).
set -e
cd "$(dirname "$0")/.."
xcodegen generate >/dev/null
xcodebuild build -project AMSHomeWatch.xcodeproj -scheme AMSHomeWatchMac -configuration Release -derivedDataPath build/dev \
  -allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER" \
  2>&1 | grep -E "error:|BUILD (SUCCEEDED|FAILED)" | sort -u
