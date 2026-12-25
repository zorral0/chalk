#!/bin/sh
# Runs the tests, using Xcode's tools.
cd "$(dirname "$0")" || exit 1
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
exec swift test --scratch-path .build/tests "$@"
