#!/usr/bin/env bash
# Validates the workflow inputs (they may come from anyone, through the
# request service in worker/),
# picks the runner and target triple, and resolves the current stable Zed
# version, which is always the one that gets built.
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

version=$(curl -fsSL "https://cloud.zed.dev/releases/stable/latest/asset?asset=zed&os=${TARGET_OS}&arch=${TARGET_ARCH}" | jq -r .version)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "unexpected response from the Zed API: '$version'"

# Ask LLVM directly instead of matching `--print target-cpus`, which omits
# aliases that are still accepted (e.g. apple-m1). The target's std is not needed.
if rustc --print cfg --target "$triple" -C "target-cpu=$TARGET_CPU" 2>&1 | grep -q "not a recognized processor"; then
    fail "'$TARGET_CPU' is not a valid CPU for $triple (see rustc --print target-cpus --target $triple)"
fi

{
    echo "version=$version"
    echo "runner=$runner"
    echo "triple=$triple"
} >> "$GITHUB_OUTPUT"
echo "VERSION=$version" >> "$GITHUB_ENV"
echo "Build: Zed v$version for $triple, target-cpu=$TARGET_CPU on $runner"
