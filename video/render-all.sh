#!/usr/bin/env bash
# Renders tutorials as 720x1280 MP4s for the app (small for mobile data).
# Usage: bash render-all.sh [id ...]   (no ids = every tutorial)
set -e
ids="$@"
if [ -z "$ids" ]; then ids=$(node -e "const s=require('fs').readdirSync('src/tutorials',{withFileTypes:true}).filter(d=>d.isDirectory()).map(d=>d.name);console.log(s.join(' '))"); fi
for id in $ids; do
  echo "== $id"
  npx remotion render src/index.ts "$id" "out/720/$id.mp4" \
    --crf=26 --audio-bitrate=64k \
    --browser-executable="C:/Program Files/Google/Chrome/Application/chrome.exe" --log=error
done
ls -la out/720
