#!/bin/bash
set -euo pipefail
stage=$(mktemp -d .build/dmg.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/image"
ditto build/MacTwix.app "$stage/image/MacTwix.app"
ln -s /Applications "$stage/image/Applications"
hdiutil create -volname MacTwix -srcfolder "$stage/image" -format UDZO "$stage/MacTwix.dmg"
hdiutil verify -quiet "$stage/MacTwix.dmg"
mv "$stage/MacTwix.dmg" build/MacTwix.dmg
