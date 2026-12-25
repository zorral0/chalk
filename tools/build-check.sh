#!/bin/zsh
# Builds for the simulator and lists what's wrong, nothing else.
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
xcodebuild -project iOS/Chalk.xcodeproj -scheme Chalk -destination 'generic/platform=iOS Simulator' -derivedDataPath .build-ios -configuration Debug SWIFT_OPTIMIZATION_LEVEL=-O ONLY_ACTIVE_ARCH=YES ARCHS=arm64 build > build/phone-build.log 2>&1 && echo built
grep -E "(error|warning): " build/phone-build.log | grep -v "appintents\|Metadata" | sed 's/ (in target.*//; s/.*Strava\///' | sort -u | head -${1:-60}
