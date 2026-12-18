#!/bin/bash
# Release template. Scripts/release.sh pins the DMG URL and SHA-256 here.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
readonly version='@VERSION@'
readonly sha256='@SHA256@'
readonly url='https://github.com/@REPO@/releases/download/v@VERSION@/MacTwix.dmg'

fail() { printf 'MacTwix: %s\n' "$*" >&2; exit 1; }
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"; }

cleanup() {
    if [[ -n "$stage" ]]; then
        if [[ -e "$stage/old.app" && ! -e "$target" ]]; then
            mv "$stage/old.app" "$target" || { echo "Backup: $stage/old.app" >&2; return; }
        fi
        if [[ -e "$stage/old.app" && "$installed" != yes ]]; then
            echo "Backup: $stage/old.app" >&2
        else
            rm -rf "$stage"
        fi
    fi
    if [[ "$mounted" == yes ]]; then
        hdiutil detach -quiet "$work/image" || { echo "Eject $work/image in Finder." >&2; return; }
    fi
    rm -rf "$work"
}

main() {
    [[ $(uname -s) == Darwin ]] || fail "Requires macOS."
    [[ ${sha256} =~ ^[a-f0-9]{64}$ ]] || fail "Use install.sh from a MacTwix release, not the source template."
    local os
    os=$(sw_vers -productVersion)
    (( ${os%%.*} >= 26 )) || fail "Requires macOS 26 or later."
    local dir=/Applications dmg='' launch=yes
    if [[ ! -e /Applications/MacTwix.app && ( ! -w /Applications || -e "$HOME/Applications/MacTwix.app" ) ]]; then
        dir="$HOME/Applications"
    fi
    while (( $# )); do
        case "$1" in
            --dir) dir=${2:?Missing application directory}; shift 2 ;;
            --dmg) dmg=${2:?Missing DMG path}; shift 2 ;;
            --no-open) launch=no; shift ;;
            *) fail "Usage: install.sh [--dmg PATH] [--dir DIRECTORY] [--no-open]" ;;
        esac
    done
    [[ "$dir" == /* ]] || fail "Use an absolute destination directory."
    mkdir -p "$dir"
    [[ -w "$dir" ]] || fail "Cannot write to $dir. Try --dir \"\$HOME/Applications\"."
    target="$dir/MacTwix.app"
    [[ ! -L "$target" ]] || fail "Refusing to replace a symlink."
    if [[ -e "$target" ]]; then
        [[ $(plist "$target" CFBundleIdentifier) == app.f8play.F8Play ]] || fail "Unrecognized application at $target."
        if ps -axww -o command= | awk -v bin="$target/Contents/MacOS/MacTwix" '
            $0 == bin || index($0, bin " ") == 1 { running=1 } END { exit !running }'; then
            fail "Quit MacTwix using its Quit button, then retry."
        fi
    fi
    work=$(mktemp -d "${TMPDIR:-/tmp}/MacTwix.XXXXXXXX")
    stage='' mounted=no installed=no
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM
    if [[ -n "$dmg" ]]; then
        cp "$dmg" "$work/MacTwix.dmg"
    else
        echo "Downloading MacTwix $version..."
        curl -q -fsSL --proto '=https' --proto-redir '=https' --retry 2 --connect-timeout 20 \
            -o "$work/MacTwix.dmg" "$url"
    fi
    (cd "$work" && printf '%s  MacTwix.dmg\n' "$sha256" | shasum -a 256 -c -) || fail "DMG checksum mismatch."
    mkdir "$work/image"
    hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$work/image" "$work/MacTwix.dmg"
    mounted=yes
    local app="$work/image/MacTwix.app" requirement oldbuild newbuild
    [[ -d "$app" && ! -L "$app" && $(plist "$app" CFBundleIdentifier) == app.f8play.F8Play &&
       $(plist "$app" CFBundleShortVersionString) == "$version" ]] || fail "Unexpected application or version."
    codesign --verify --deep --strict "$app"
    if [[ -e "$target" ]]; then
        requirement=$(codesign -d -r- "$target" 2>&1 | sed -n 's/^.*designated => //p')
        [[ -n "$requirement" ]] && codesign --verify --strict -R="$requirement" "$app" ||
            fail "The new app does not match your installed signature. No files changed."
        oldbuild=$(plist "$target" CFBundleVersion)
        newbuild=$(plist "$app" CFBundleVersion)
        [[ "$oldbuild" =~ ^[0-9]+$ && "$newbuild" =~ ^[0-9]+$ && "$newbuild" -ge "$oldbuild" ]] ||
            fail "Cannot replace a newer or unrecognized build."
    fi

    stage=$(mktemp -d "$dir/.MacTwix.XXXXXXXX")
    ditto "$app" "$stage/new.app"
    codesign --verify --deep --strict "$stage/new.app"
    if [[ -e "$target" ]]; then mv "$target" "$stage/old.app"; fi
    mv "$stage/new.app" "$target"
    installed=yes
    echo "MacTwix $version installed in $dir"
    if [[ "$launch" == yes ]]; then open "$target"; fi
}

# No installation steps run until the complete function has been downloaded.
main "$@"
