#!/bin/zsh
# Builds the iPhone app and opens it in a simulator.
# Usage: tools/test-phone.sh [app arguments]   NO_BUILD=1 skips the build. PHONE=<simulator id> picks one.
# Handy arguments: --sample --fresh --tab log|training|gym --card run|race|session|start|lifting --page <name> --detent low|large --look dark|light --still
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}; P=${PHONE:-booted}
mkdir -p build
if [ -z "$NO_BUILD" ]; then
  tools/build-check.sh || exit 1
  grep -q "BUILD SUCCEEDED" build/phone-build.log || exit 1
  xcrun simctl install "$P" .build-ios/Build/Products/Debug-iphonesimulator/Chalk.app || exit 1
  sleep 3 # the simulator closes an app that opens while it is still finishing the install
fi
xcrun simctl launch --terminate-running-process "$P" local.chalk.phone "$@"
