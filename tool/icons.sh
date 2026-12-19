#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rsvg-convert -w 1024 tool/app-icon.svg > "$tmp/base.png"
magick "$tmp/base.png" \( -size 1024x1024 xc:none -fill white -draw 'roundrectangle 0,0 1023,1023 225,225' \) -alpha off -compose CopyOpacity -composite "$tmp/rounded.png"
for file in ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png; do
  width=$(magick identify -format %w "$file")
  magick "$tmp/base.png" -resize "$width" -alpha off "PNG24:$file"
done
for file in macos/Runner/Assets.xcassets/AppIcon.appiconset/*.png android/app/src/main/res/mipmap-*/ic_launcher.png; do
  width=$(magick identify -format %w "$file")
  magick "$tmp/rounded.png" -resize "84%" -gravity center -background none -extent 1024x1024 -resize "$width" "PNG32:$file"
done
magick "$tmp/rounded.png" -define icon:auto-resize=256,128,64,48,32,24,16 windows/runner/resources/app_icon.ico
magick "$tmp/rounded.png" -resize 256 linux/runner/ucloud.png
