#!/usr/bin/env bash
# Free runners only guarantee 14 GB of free disk and a release build of Zed
# needs considerably more.
set -euo pipefail

case "$TARGET_OS" in
    linux)
        sudo rm -rf /usr/share/dotnet /usr/local/lib/android /opt/ghc /opt/hostedtoolcache/CodeQL /usr/local/share/boost /usr/share/swift
        sudo docker image prune --all --force || true
        ;;
    macos)
        sudo rm -rf ~/Library/Android /Library/Developer/CoreSimulator/Profiles/Runtimes /Users/runner/hostedtoolcache || true
        xcrun simctl delete all || true
        ;;
    *)
        echo "Nothing to free on $TARGET_OS."
        exit 0
        ;;
esac
df -h /
