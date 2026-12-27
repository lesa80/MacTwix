#!/bin/bash
# Invoked from the signed bundle. Only the disk image comes from GitHub.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
target=$1 stage=$2 version=$3 digest=$4 build=$5
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$digest" =~ ^[a-f0-9]{64}$ ]]
[[ -d "$target" && ! -L "$target" && -d "$stage" && ! -L "$stage" ]]
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"; }
requirement=$(codesign -d -r- "$target" 2>&1 | sed -n 's/^.*designated => //p')
[[ "$requirement" == *'certificate leaf'* ]]
cd "$stage"
curl -qfsSL --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 \
    --max-filesize 104857600 -o update.dmg "https://github.com/lesa80/MacTwix/releases/download/v$version/MacTwix.dmg"
printf '%s  update.dmg\n' "$digest" | shasum -a 256 -c -
mkdir image
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$stage/image" update.dmg
trap 'hdiutil detach -quiet "$stage/image"' EXIT
[[ -d image/MacTwix.app && ! -L image/MacTwix.app ]]
ditto image/MacTwix.app MacTwix.app
codesign --verify --deep --strict -R="$requirement" MacTwix.app
[[ $(plist MacTwix.app CFBundleIdentifier) == app.f8play.F8Play ]]
[[ $(plist MacTwix.app CFBundleShortVersionString) == "$version" ]]
old=$(plist "$target" CFBundleVersion)
new=$(plist MacTwix.app CFBundleVersion)
[[ "$old" =~ ^[0-9]+$ && "$new" =~ ^[0-9]+$ && "$new" == "$build" && "$new" -gt "$old" ]]
