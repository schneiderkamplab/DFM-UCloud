#!/bin/bash
# Apply the client authentication and negotiation patches to a private source copy.
set -euo pipefail
cd "$(dirname "$0")/../apple"
revision=e5c5ca7f3a57d8a5361e8c773c9ef98d8db3ca7e
out=Vendor/swift-nio-ssh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
repo=.build/checkouts/swift-nio-ssh
if ! git -C "$repo" cat-file -e "$revision^{commit}" 2>/dev/null; then
  repo="$tmp/repo"
  git clone -q --depth 1 --branch 0.15.5 https://github.com/apple/swift-nio-ssh.git "$repo"
fi
mkdir "$tmp/src"
git -C "$repo" archive "$revision" | tar -xf - -C "$tmp/src"
(cd "$tmp/src" && git apply -p1 -) < ../tool/nio-ssh-rsa.patch
# Upgrade a known RSA-only checkout without overwriting local edits.
if [[ -d "$out" ]] && diff -qr -x .swiftpm "$tmp/src" "$out" >/dev/null; then
  (cd "$out" && git apply -p1 -) < ../tool/nio-ssh-negotiation.patch
fi
(cd "$tmp/src" && git apply -p1 -) < ../tool/nio-ssh-negotiation.patch
mkdir -p Vendor
if [[ -e "$out" ]]; then
  diff -qr -x .swiftpm "$tmp/src" "$out" || { echo "Unexpected changes in $out" >&2; exit 1; }
else
  mv "$tmp/src" "$out"
fi
