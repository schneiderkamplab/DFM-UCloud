#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle=build/linux/x64/release/bundle
test -x "$bundle/ucloud_app"
version=$(awk '/^version:/{print $2}' pubspec.yaml)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]]
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
install -d "$root"/{DEBIAN,opt/ucloud,usr/share/applications}
cp -a "$bundle/." "$root/opt/ucloud/"
install -Dm644 linux/runner/ucloud.png "$root/usr/share/icons/hicolor/256x256/apps/dk.sdu.ucloud_app.png"
install -Dm644 "$bundle/data/dk.sdu.ucloud.policy" "$root/usr/share/polkit-1/actions/dk.sdu.ucloud.policy"
cat > "$root/usr/share/applications/dk.sdu.ucloud_app.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=UCloud
Exec=/opt/ucloud/ucloud_app
Icon=dk.sdu.ucloud_app
Terminal=false
Categories=Science;Network;
DESKTOP
cat > "$root/DEBIAN/control" <<CONTROL
Package: ucloud-app
Version: $version
Architecture: amd64
Maintainer: UCloud client maintainers
Depends: polkitd, libgtk-3-0, libwebkit2gtk-4.1-0, libsecret-1-0, libstdc++6
Description: Independent UCloud research computing client
CONTROL
dpkg-deb --root-owner-group --build "$root" build/ucloud-amd64.deb
dpkg-deb --info build/ucloud-amd64.deb
