#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -x .venv/bin/python ]]; then
    uv venv --python 3.12 .venv
fi
uv pip install --python .venv/bin/python faster-whisper==1.2.1
swift build -c release
app="$PWD/dist/Live Captions.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Info.plist "$app/Contents/"
cp "$(swift build -c release --show-bin-path)/LiveCaptions" "$app/Contents/MacOS/"
cp translate.py "$app/Contents/Resources/"
/bin/ln -sfn "$PWD/.venv" "$app/Contents/Resources/runtime"
codesign --force --sign - "$app"
codesign --verify "$app"
echo "$app"
