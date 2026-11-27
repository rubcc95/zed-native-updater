#!/usr/bin/env bash
# Uploads the asset to release v<version>, creating it if needed. The .json is
# uploaded last: its presence signals that the build is ready.
set -euo pipefail

tag="v${VERSION}"

if ! gh release view "$tag" --repo "$GITHUB_REPOSITORY" >/dev/null 2>&1; then
    # Another target may be creating it at the same time; if this fails, check
    # that it exists.
    gh release create "$tag" --repo "$GITHUB_REPOSITORY" \
        --title "Zed ${tag} (native builds)" \
        --notes "Official Zed ${tag} (https://github.com/zed-industries/zed/releases/tag/${tag}) with the zed-native-updater patch, built for a specific target-cpu. Each zed-<os>-<arch>-<cpu> asset comes with its .json metadata file." \
        || gh release view "$tag" --repo "$GITHUB_REPOSITORY" >/dev/null
fi

gh release upload "$tag" "$ASSET_FILE" --repo "$GITHUB_REPOSITORY" --clobber
gh release upload "$tag" "$METADATA_FILE" --repo "$GITHUB_REPOSITORY" --clobber
echo "Published: ${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/releases/tag/${tag}"
