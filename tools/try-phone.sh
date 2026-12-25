#!/bin/zsh
# Builds for the simulator, puts it on the one that's open and takes pictures. Same arguments as shots.sh, after the output.
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
tools/build-check.sh | grep -v '^ ' ; grep -q "BUILD SUCCEEDED" build/phone-build.log || exit 1
xcrun simctl install booted .build-ios/Build/Products/Debug-iphonesimulator/Chalk.app && tools/shots.sh "$@"
