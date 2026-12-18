#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../build/release"
shasum -a 256 -c SHA256SUMS
testdir=$(mktemp -d "${TMPDIR:-/tmp}/MacTwixTest.XXXXXXXX")
trap 'rm -rf "$testdir"' EXIT
dest="$testdir/My Applications"
target="$dest/MacTwix.app"
install_test() {
    /bin/bash install.sh --no-open --dir "$dest" --dmg "$1"
}
must_fail() {
    if install_test "$1" >"$testdir/output" 2>&1; then
        echo "Expected installer failure: $2" >&2
        exit 1
    fi
    grep -F "$2" "$testdir/output"
}
printf 'invalid image' > "$testdir/corrupt.dmg"
must_fail "$testdir/corrupt.dmg" 'checksum mismatch'
[[ ! -e "$target" ]]
mkdir -p "$target"
touch "$target/sentinel"
must_fail MacTwix.dmg 'Unrecognized application'
[[ -f "$target/sentinel" ]]
mv "$target" "$testdir/unrelated.app"
ln -s "$testdir/unrelated.app" "$target"
must_fail MacTwix.dmg 'symlink'
unlink "$target"
install_test MacTwix.dmg
codesign --verify --strict --deep "$target"
diff -qr ../MacTwix.app "$target"
# Run a second time through stdin, as in the published one-liner.
/bin/bash -s -- --no-open --dir "$dest" --dmg MacTwix.dmg < install.sh
diff -qr ../MacTwix.app "$target"
echo 'Installer tests passed.'
