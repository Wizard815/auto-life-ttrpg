#!/bin/bash
# Runs the kit's tests on a local copy (never on a network share).
#   bash test.sh                  all kit checks
#   bash test.sh tests/test_kit.gd
set -e
cd "$(dirname "$0")"
G=${GODOT:-~/Applications/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64}
bash tools/get_engine.sh
L=~/.cache/auto-life-ttrpg-run
mkdir -p "$L"
rsync -a --delete --exclude .godot --exclude .git ./ "$L/"
cd "$L"
"$G" --headless --path . --import >/dev/null 2>&1 || true
"$G" --headless --path . -s "${1:-tests/test_kit.gd}" -- "${@:2}"
