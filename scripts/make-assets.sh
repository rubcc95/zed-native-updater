#!/usr/bin/env bash
# Renames the official bundle to <asset stem>.<ext> (see validate-inputs.sh)
# and writes its .json metadata, which the client checks before downloading.
set -euo pipefail

[[ -f "$BUNDLE_PATH" ]] || { echo "::error::bundle $BUNDLE_PATH does not exist"; exit 1; }

case "$TARGET_OS" in
    windows) extension=exe ;;
    linux)   extension=tar.gz ;;
    macos)   extension=dmg ;;
esac

asset="${ASSET_STEM}.${extension}"
metadata_name=$(basename "$METADATA_PATH")
mkdir -p out
cp "$BUNDLE_PATH" "out/$asset"

if command -v sha256sum >/dev/null 2>&1; then
    asset_sha256=$(sha256sum "out/$asset" | cut -d' ' -f1)
else
    asset_sha256=$(shasum -a 256 "out/$asset" | cut -d' ' -f1)
fi

jq -n \
    --arg version "$VERSION" \
    --arg channel "$CHANNEL" \
    --arg os "$TARGET_OS" \
    --arg arch "$TARGET_ARCH" \
    --arg cpu "$TARGET_CPU" \
    --arg asset "$asset" \
    --arg asset_sha256 "$asset_sha256" \
    --arg zed_commit "$ZED_COMMIT" \
    --arg patch_sha256 "$PATCH_SHA256" \
    --arg run_url "${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}" \
    '{version: $version, channel: $channel, os: $os, arch: $arch, cpu: $cpu, asset: $asset,
      asset_sha256: $asset_sha256, zed_commit: $zed_commit, patch_sha256: $patch_sha256,
      run_url: $run_url}' \
    > "out/$metadata_name"

cat "out/$metadata_name"
{
    echo "ASSET_FILE=out/$asset"
    echo "METADATA_FILE=out/$metadata_name"
} >> "$GITHUB_ENV"
