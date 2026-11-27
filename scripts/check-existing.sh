#!/usr/bin/env bash
# Skips the build when the `builds` branch already has matching metadata for
# this version and CPU and the release still has its asset.
set -euo pipefail

skip=false

# Through the API, unlike raw.githubusercontent.com, there is no cache.
if metadata=$(gh api -H "Accept: application/vnd.github.raw+json" \
        "repos/${GITHUB_REPOSITORY}/contents/${METADATA_PATH}?ref=builds" 2>/dev/null); then
    # Metadata from before nightly builds has no channel: it is stable.
    if jq -e --arg version "$VERSION" --arg channel "$CHANNEL" \
        --arg os "$TARGET_OS" --arg arch "$TARGET_ARCH" --arg cpu "$TARGET_CPU" \
        '.version == $version and (.channel // "stable") == $channel
         and .os == $os and .arch == $arch and .cpu == $cpu' <<<"$metadata" >/dev/null; then
        asset=$(jq -r .asset <<<"$metadata")
        if gh release view "$RELEASE_TAG" --repo "$GITHUB_REPOSITORY" --json assets --jq '.assets[].name' 2>/dev/null \
            | grep -qxF "$asset"; then
            skip=true
            echo "$CHANNEL v${VERSION} for ${TARGET_OS}-${TARGET_ARCH}-${TARGET_CPU} is already published; skipping the build."
        else
            echo "::warning::${METADATA_PATH} exists but release ${RELEASE_TAG} has no ${asset}; rebuilding."
        fi
    elif [[ "$CHANNEL" == nightly ]]; then
        echo "${METADATA_PATH} has an older nightly; building v${VERSION}."
    else
        echo "::warning::${METADATA_PATH} exists but does not match; rebuilding."
    fi
fi

echo "skip=$skip" >> "$GITHUB_OUTPUT"
