#!/usr/bin/env bash
# Records the voice clips for one tutorial, then measures them.
# Usage: bash voice.sh <tutorial-id>
set -e
id="$1"
mkdir -p "public/voice/$id"
powershell -NoProfile -ExecutionPolicy Bypass -File tts.ps1 -ScriptJson "src/tutorials/$id/script.json" -OutDir "public/voice/$id" > /dev/null
node durations.mjs "$id"
