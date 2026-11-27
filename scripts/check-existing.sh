#!/usr/bin/env bash
# Skips the build when the release already has matching metadata for this
# version and CPU.
set -euo pipefail

base="zed-${TARGET_OS}-${TARGET_ARCH}-${TARGET_CPU}"
skip=false
tmp=$(mktemp -d)

if gh release download "v${VERSION}" --repo "$GITHUB_REPOSITORY" --pattern "${base}.json" --dir "$tmp" 2>/dev/null; then
    if jq -e --arg version "$VERSION" --arg os "$TARGET_OS" --arg arch "$TARGET_ARCH" --arg cpu "$TARGET_CPU" \
        '.version == $version and .os == $os and .arch == $arch and .cpu == $cpu' "$tmp/${base}.json" >/dev/null; then
        skip=true
        echo "v${VERSION} for ${TARGET_OS}-${TARGET_ARCH}-${TARGET_CPU} is already published; skipping the build."
    else
        echo "::warning::${base}.json exists but does not match; rebuilding."
    fi
fi

echo "skip=$skip" >> "$GITHUB_OUTPUT"
