#!/bin/zsh
# Draws the watch's screens on the Mac: tools/draw-watch.sh <folder> [40|44|46] [numbers|pages|flash|lists|gym|all] [imperial]
cd "${0:A:h}/draw-watch"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build 2>&1 | grep -E "error:" | sort -u | cut -c1-240 | head -20
.build/debug/DrawWatch "$@"
