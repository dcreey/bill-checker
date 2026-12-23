#!/bin/sh
# Build, install on the bill-checker simulator, open a sample and take a screenshot.
# Usage: tools/shoot.sh <out.png> <sample[,sample]> [demoScreen] [lang]
# Calls CoreSimulator's simctl directly: on this machine Xcode's simctl wrapper tries to run first-launch setup (needs admin).
set -e
S=/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/Resources/bin/simctl
D=$($S list devices | grep "bill-checker (" | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/' | head -1)
APP=build/dd/Build/Products/Debug-iphonesimulator/BillChecker.app
$S install "$D" "$APP"
$S terminate "$D" org.usefulailab.BillChecker 2>/dev/null || true
$S launch "$D" org.usefulailab.BillChecker -demo "$2" -demoScreen "${3:-results}" -lang "${4:-en}" >/dev/null
sleep "${WAIT:-7}"
$S io "$D" screenshot "$1" >/dev/null 2>&1
echo "$1"
