#!/bin/zsh
# Runs the ChoreTracker UI tests on a simulator.
#
# The test target builds with the XCTest runner (no TEST_HOST), which xcodebuild
# installs on its own. The app under test is NOT installed by that step, so it
# has no Home Screen icon and the quick-action test can't long-press it. This
# script installs the built app first, then runs the already-built tests.
#
#   ./Scripts/run-ui-tests.sh
#   DEST='platform=iOS Simulator,name=iPhone 15' ./Scripts/run-ui-tests.sh
set -euo pipefail

PROJECT=ChoreTracker.xcodeproj
SCHEME=ChoreTrackerUITest
CONFIG=Debug
DEST=${DEST:-'platform=iOS Simulator,name=iPhone 18 Pro'}
DERIVED=${DERIVED:-./build}
cd "$(dirname "$0")/.."

xcodebuild build-for-testing \
  -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIG" \
  -destination "$DEST" -derivedDataPath "$DERIVED"

APP="$DERIVED/Build/Products/${CONFIG}-iphonesimulator/ChoreTracker.app"
[[ -d "$APP" ]] || { echo "no built app at $APP" >&2; exit 1; }

# Exported so the tests attach to whatever PRODUCT_BUNDLE_IDENTIFIER is set to.
export CHORE_APP_BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")"
echo "app bundle id: $CHORE_APP_BUNDLE_ID"

xcrun simctl install booted "$APP"

xcodebuild test-without-building \
  -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIG" \
  -destination "$DEST" -derivedDataPath "$DERIVED"
