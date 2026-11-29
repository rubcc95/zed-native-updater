#!/usr/bin/env bash
# Validates the workflow inputs (they may come from anyone, through the
# request service in worker.js), picks the runner and target triple, and
# checks the current Zed version of the channel (LATEST_VERSION, downloaded
# by the workflow), which is always the one that gets built. Also works out
# where the build is published:
#
#   channel  zed ref         release   metadata (builds branch)     asset
#   stable   tag vX.Y.Z      vX.Y.Z    vX.Y.Z/zed-<target>.json     zed-<target>.<ext>
#   nightly  commit <sha>    nightly   nightly/zed-<target>.json    zed-<target>-nightly.<n>.<ext>
#
# Nightly metadata is overwritten by each build; the asset carries the build
# number so a new build never replaces a file someone may be downloading.
set -euo pipefail

fail() {
    echo "::error::$1"
    exit 1
}

[[ "$TARGET_CPU" =~ ^[A-Za-z0-9._-]{1,64}$ ]] || fail "invalid cpu: '$TARGET_CPU'"
# "native" would be the CPU of the GitHub runner, not the user's.
[[ "$TARGET_CPU" != "native" ]] || fail "'native' cannot be used here: give the actual CPU name (e.g. skylake, znver4)"

case "$TARGET_OS-$TARGET_ARCH" in
    windows-x86_64)  runner=windows-2022;      triple=x86_64-pc-windows-msvc ;;
    windows-aarch64) runner=windows-11-arm;    triple=aarch64-pc-windows-msvc ;;
    linux-x86_64)    runner=ubuntu-22.04;      triple=x86_64-unknown-linux-gnu ;;
    linux-aarch64)   runner=ubuntu-22.04-arm;  triple=aarch64-unknown-linux-gnu ;;
    macos-aarch64)   runner=macos-26;          triple=aarch64-apple-darwin ;;
    macos-x86_64)    runner=macos-26-intel;    triple=x86_64-apple-darwin ;;
    *) fail "unsupported os/arch combination: $TARGET_OS-$TARGET_ARCH" ;;
esac

version=$LATEST_VERSION
base="zed-${TARGET_OS}-${TARGET_ARCH}-${TARGET_CPU}"

case "$CHANNEL" in
    stable)
        [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "unexpected response from the Zed API: '$version'"
        zed_ref="v${version}"
        release_tag="v${version}"
        metadata_path="v${version}/${base}.json"
        asset_stem="$base"
        ;;
    nightly)
        [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\+nightly\.([0-9]+)\.([0-9a-f]{40})$ ]] \
            || fail "unexpected response from the Zed API: '$version'"
        number=${BASH_REMATCH[1]}
        zed_ref=${BASH_REMATCH[2]}
        release_tag=nightly
        metadata_path="nightly/${base}.json"
        asset_stem="${base}-nightly.${number}"
        ;;
    *) fail "unsupported channel: '$CHANNEL'" ;;
esac

# The official build of that same version (from the same API response): the
# build is checked against it (check-abi.sh).
official_url=$OFFICIAL_URL
[[ "$official_url" =~ ^https://[A-Za-z0-9.-]+/[A-Za-z0-9._+/-]+$ ]] \
    || fail "unexpected official asset URL from the Zed API: '$official_url'"

# Ask LLVM directly instead of matching `--print target-cpus`, which omits
# aliases that are still accepted (e.g. apple-m1). The target's std is not needed.
if rustc --print cfg --target "$triple" -C "target-cpu=$TARGET_CPU" 2>&1 | grep -q "not a recognized processor"; then
    fail "'$TARGET_CPU' is not a valid CPU for $triple (see rustc --print target-cpus --target $triple)"
fi

{
    echo "version=$version"
    echo "runner=$runner"
    echo "triple=$triple"
    echo "zed_ref=$zed_ref"
    echo "release_tag=$release_tag"
    echo "metadata_path=$metadata_path"
    echo "asset_stem=$asset_stem"
    echo "official_url=$official_url"
} >> "$GITHUB_OUTPUT"
{
    echo "VERSION=$version"
    echo "RELEASE_TAG=$release_tag"
    echo "METADATA_PATH=$metadata_path"
} >> "$GITHUB_ENV"
echo "Build: Zed $CHANNEL v$version ($zed_ref) for $triple, target-cpu=$TARGET_CPU on $runner"
