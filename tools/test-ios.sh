#!/bin/sh
# Runs BillCore's unit tests on the bill-checker iOS simulator. Needed on this machine because xcodebuild can't drive
# simulators here (CoreSimulator older than Xcode expects); on a normal setup `xcodebuild test -scheme BillChecker` works.
set -e
cd "$(dirname "$0")/.."
S=/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/Resources/bin/simctl
D=$($S list devices | grep "bill-checker (" | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/' | head -1)
xcodebuild build-for-testing -project BillChecker.xcodeproj -scheme BillChecker -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/dd CODE_SIGNING_ALLOWED=NO > build/bft.log 2>&1 || { grep error: build/bft.log; exit 1; }
PLAT="$(xcode-select -p)/Platforms/iPhoneSimulator.platform/Developer"
BUNDLE="$PWD/build/dd/Build/Products/Debug-iphonesimulator/BillCoreTests-iOS.xctest"
SIMCTL_CHILD_DYLD_FRAMEWORK_PATH="$PLAT/Library/Frameworks:$PLAT/usr/lib" SIMCTL_CHILD_DYLD_LIBRARY_PATH="$PLAT/usr/lib" \
  "$S" spawn "$D" "$PLAT/Library/Xcode/Agents/xctest" "$BUNDLE"
