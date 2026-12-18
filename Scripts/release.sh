#!/bin/bash
set -euo pipefail
repo=${GITHUB_REPOSITORY:-lesa80/MacTwix}
[[ "$repo" =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] || { echo 'Invalid GitHub repository.' >&2; exit 1; }
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
grep -Fq "/releases/download/v$version/install.sh" docs/RELEASE_NOTES.md || {
    echo "Update the version in docs/RELEASE_NOTES.md before packaging." >&2
    exit 1
}
app=build/MacTwix.app/Contents
for file in "$app/MacOS/MacTwix" "$app/Frameworks/MediaRemoteAdapter.framework/MediaRemoteAdapter"; do
    for arch in arm64 x86_64; do lipo -verify_arch "$arch" "$file"; done
done
cmp LICENSE "$app/Resources/MacTwix-LICENSE.txt"
cmp Vendor/MediaRemoteAdapter/LICENSE "$app/Resources/MediaRemoteAdapter-LICENSE.txt"
mkdir -p build/release
cp build/MacTwix.dmg build/release/
sha=$(shasum -a 256 build/release/MacTwix.dmg | awk '{ print $1 }')
sed -e "s|@REPO@|$repo|g" -e "s|@VERSION@|$version|g" -e "s|@SHA256@|$sha|g" \
    Scripts/install.sh > build/release/install.sh
cd build/release
chmod 755 install.sh
bash -n install.sh
shasum -a 256 MacTwix.dmg install.sh > SHA256SUMS
echo "MacTwix v$version for $repo"
cat SHA256SUMS
