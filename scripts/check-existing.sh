#!/usr/bin/env bash
# Skips the build when the `builds` branch already has matching metadata for
# this version and CPU and the release still has its asset.
set -euo pipefail

base="zed-${TARGET_OS}-${TARGET_ARCH}-${TARGET_CPU}"
path="v${VERSION}/${base}.json"
skip=false

# Through the API, unlike raw.githubusercontent.com, there is no cache.
if metadata=$(gh api -H "Accept: application/vnd.github.raw+json" \
        "repos/${GITHUB_REPOSITORY}/contents/${path}?ref=builds" 2>/dev/null); then
    if jq -e --arg version "$VERSION" --arg os "$TARGET_OS" --arg arch "$TARGET_ARCH" --arg cpu "$TARGET_CPU" \
        '.version == $version and .os == $os and .arch == $arch and .cpu == $cpu' <<<"$metadata" >/dev/null; then
        asset=$(jq -r .asset <<<"$metadata")
        if gh release view "v${VERSION}" --repo "$GITHUB_REPOSITORY" --json assets --jq '.assets[].name' 2>/dev/null \
            | grep -qxF "$asset"; then
            skip=true
            echo "v${VERSION} for ${TARGET_OS}-${TARGET_ARCH}-${TARGET_CPU} is already published; skipping the build."
        else
            echo "::warning::${path} exists but release v${VERSION} has no ${asset}; rebuilding."
        fi
    else
        echo "::warning::${path} exists but does not match; rebuilding."
    fi
fi

echo "skip=$skip" >> "$GITHUB_OUTPUT"
