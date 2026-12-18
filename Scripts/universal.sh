#!/bin/bash
set -euo pipefail
mkdir -p .build/universal
for arch in arm64 x86_64; do
    options=(-c release --triple "${arch}-apple-macosx26.0" --scratch-path ".build/dist-$arch")
    swift build "${options[@]}" --product MacTwix
    bin=$(swift build "${options[@]}" --show-bin-path)
    cp "$bin/MacTwix" ".build/universal/$arch"
done
lipo -create .build/universal/{arm64,x86_64} -output .build/universal/MacTwix
for arch in arm64 x86_64; do lipo -verify_arch "$arch" .build/universal/MacTwix; done
