#!/bin/bash
# Archive, export and upload one TestFlight build.
#
#   ASC_KEY_ID=...  ASC_ISSUER_ID=...  tools/release_testflight.sh
#
# Runs only on a clean working copy of main that is pushed (HEAD == origin/main), so every build in TestFlight is a
# commit anyone can find on GitHub. The App Store Connect app record for org.usefulailab.BillChecker must exist first
# (Apps → New App; Apple's API can't create it).
#
# The API key file must be in ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8 (altool finds it there). Raise
# CURRENT_PROJECT_VERSION in project.yml before each upload: Apple rejects a repeated build number.
set -euo pipefail
: "${ASC_KEY_ID:?set ASC_KEY_ID}"; : "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
TEAM="${TEAM_ID:-C84MKW6B2K}"
cd "$(dirname "$0")/.."

# The gate: clean, on main, and pushed.
if [ -n "$(git status --porcelain)" ]; then echo "Working copy has changes; commit or stash them first." >&2; exit 1; fi
if [ "$(git rev-parse --abbrev-ref HEAD)" != main ]; then echo "Not on main." >&2; exit 1; fi
git fetch --quiet origin main
if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then echo "main isn't pushed (HEAD != origin/main)." >&2; exit 1; fi

OUT="$(mktemp -d)"
# The API key also signs in for provisioning, so the bundle id is registered and its profile made without an Xcode account.
AUTH=(-authenticationKeyPath "$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
xcodegen generate
xcodebuild archive -project BillChecker.xcodeproj -scheme BillChecker -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$OUT/dd" -archivePath "$OUT/BillChecker.xcarchive" -allowProvisioningUpdates "${AUTH[@]}"
# manageAppVersionAndBuildNumber off: otherwise the export raises the build number past App Store Connect's newest, and
# the uploaded number no longer matches project.yml (seen in Exnay, 2026-12-07).
cat > "$OUT/Export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string><key>destination</key><string>export</string>
<key>teamID</key><string>$TEAM</string><key>signingStyle</key><string>automatic</string>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$OUT/BillChecker.xcarchive" -exportOptionsPlist "$OUT/Export.plist" -exportPath "$OUT/ipa" -allowProvisioningUpdates "${AUTH[@]}"
xcrun altool --upload-app -f "$OUT/ipa/BillChecker.ipa" -t ios --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
echo "Uploaded from $OUT"
