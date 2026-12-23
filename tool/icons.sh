#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Ubuntu 24.04 packages ImageMagick 6. Newer releases use the magick CLI.
if command -v magick >/dev/null; then
  render=(magick)
  inspect=(magick identify)
else
  render=(convert)
  inspect=(identify)
fi
rsvg-convert -w 1024 tool/app-icon.svg > "$tmp/base.png"
"${render[@]}" "$tmp/base.png" \( -size 1024x1024 xc:none -fill white -draw 'roundrectangle 0,0 1023,1023 225,225' \) -alpha off -compose CopyOpacity -composite "$tmp/rounded.png"
for file in ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png; do
  width=$("${inspect[@]}" -format %w "$file")
  "${render[@]}" "$tmp/base.png" -resize "$width" -alpha off "PNG24:$file"
done
for file in macos/Runner/Assets.xcassets/AppIcon.appiconset/*.png android/app/src/main/res/mipmap-*/ic_launcher.png; do
  width=$("${inspect[@]}" -format %w "$file")
  "${render[@]}" "$tmp/rounded.png" -resize "84%" -gravity center -background none -extent 1024x1024 -resize "$width" -strip "PNG32:$file"
done
"${render[@]}" "$tmp/rounded.png" -define icon:auto-resize=256,128,64,48,32,24,16 windows/runner/resources/app_icon.ico
"${render[@]}" "$tmp/rounded.png" -resize 256 linux/runner/ucloud.png
