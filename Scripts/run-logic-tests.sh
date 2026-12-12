#!/bin/zsh
# Runs the ChoreTracker pure-logic unit tests (ChoreTrackerLogicTests) on a simulator.
#
# These are host-app unit tests (TEST_HOST points at the app), so unlike the UI
# tests xcodebuild installs the app and the test bundle itself — there is no
# runner setup or manual app install here.
#
#   ./Scripts/run-logic-tests.sh
#   DEST='platform=iOS Simulator,name=iPhone 15' ./Scripts/run-logic-tests.sh
set -euo pipefail

PROJECT=ChoreTracker.xcodeproj
SCHEME=ChoreTrackerLogicTest
CONFIG=Debug
DEST=${DEST:-'platform=iOS Simulator,name=iPhone 18 Pro'}
DERIVED=${DERIVED:-./build}
cd "$(dirname "$0")/.."

xcodebuild test \
  -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIG" \
  -destination "$DEST" -derivedDataPath "$DERIVED"