#!/bin/bash
set -euo pipefail

app=${1:?Expected a path to MacTwix.app}
identity=${SIGNING_IDENTITY:-}
if [[ -z "$identity" ]]; then
    # A local, self-signed leaf intentionally has no system trust override.
    identity=$(security find-identity -p codesigning |
        awk -F'"' '$2 == "F8Play Local Code Signing" { split($1,a," "); print a[2] }' | sort -u)
    if [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]]; then
        echo "Expected exactly one local signing identity. See README.md or set SIGNING_IDENTITY." >&2
        exit 1
    fi
fi
if [[ "$identity" == "-" ]]; then
    echo "Ad hoc signing cannot preserve Accessibility permissions." >&2
    exit 1
fi
codesign --force --sign "$identity" --timestamp=none "$app/Contents/Frameworks/MediaRemoteAdapter.framework"
codesign --force --sign "$identity" --timestamp=none "$app"
codesign --verify --deep --strict "$app"
requirement=$(codesign -d -r- "$app" 2>&1 | sed -n 's/^.*designated => //p')
if [[ "$requirement" != *'identifier "app.f8play.F8Play"'* || "$requirement" == *cdhash* ]]; then
    echo "Unexpected MacTwix designated requirement: $requirement" >&2
    exit 1
fi
installed=/Applications/MacTwix.app
if [[ ! -d "$installed" ]]; then
    # Preserve the previous app's signing requirement during the name change.
    installed=/Applications/F8Play.app
fi
if [[ -d "$installed" ]]; then
    prior=$(codesign -d -r- "$installed" 2>&1 | sed -n 's/^.*designated => //p')
    if [[ "$prior" == cdhash* ]]; then
        echo "First migration from ad hoc signing. Grant Accessibility once after installation."
    elif [[ -z "$prior" ]] || ! codesign --verify -R="$prior" "$app"; then
        echo "The installed app requires a different signer. Refusing to package this update." >&2
        exit 1
    fi
fi
echo "MacTwix: $requirement"
