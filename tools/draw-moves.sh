#!/bin/zsh
# Draws the moving figures on the Mac: tools/draw-moves.sh <folder> [movement or exercise ids | icons]
cd "${0:A:h}/draw-moves"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build 2>&1 | grep -E "error" | sort -u | cut -c1-240 | head -20
.build/debug/DrawMoves "$@"
