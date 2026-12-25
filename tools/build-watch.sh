#!/bin/zsh
# Builds the watch app without signing it, and shows only what went wrong.
cd "${0:A:h}/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -project iOS/Chalk.xcodeproj -scheme ChalkWatch -destination 'generic/platform=watchOS' -derivedDataPath .build-watch CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "^/.*(error|warning):|BUILD" | sort -u | cut -c1-260 | head -${1:-40}
