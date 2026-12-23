#!/bin/bash
set -euo pipefail

# Assemble from an empty tree so files removed between versions cannot leak into releases.
mkdir -p build .build
temp=$(mktemp -d .build/package.XXXXXXXX)
trap 'rm -rf "$temp"' EXIT
contents="$temp/MacTwix.app/Contents"
vendor=Vendor/MediaRemoteAdapter
mkdir -p "$contents"/{MacOS,Resources,Frameworks}
cp "${1:?Expected executable}" "$contents/MacOS/MacTwix"
cp Resources/Info.plist "$contents/"
cp Scripts/prepare-update.sh "$contents/Resources/"
cp -R Resources/*.lproj "$contents/Resources/"
cp .build/AppIcon.icns "$vendor/bin/mediaremote-adapter.pl" "$contents/Resources/"
cp "$vendor/LICENSE" "$contents/Resources/MediaRemoteAdapter-LICENSE.txt"
if [[ -f LICENSE ]]; then cp LICENSE "$contents/Resources/MacTwix-LICENSE.txt"; fi
ditto .build/media-remote/MediaRemoteAdapter.framework "$contents/Frameworks/MediaRemoteAdapter.framework"
bash Scripts/sign.sh "$temp/MacTwix.app"

# Only replace our generated build output.
if [[ -e build/MacTwix.app ]]; then mv build/MacTwix.app "$temp/previous.app"; fi
mv "$temp/MacTwix.app" build/MacTwix.app
