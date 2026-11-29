#!/usr/bin/env bash
# Linux and macOS part of the Bundle step (bundle.ps1 is the Windows one): runs
# the official bundle script from the Zed checkout and sets the outputs `path`
# (from the workspace root) and `name` of the bundle.
set -euo pipefail

case "$TARGET_OS" in
    linux)
        [[ -f /.dockerenv ]] || { echo "::error::not running in the build container (start-build-env.sh)"; exit 1; }
        # No debug info: it doesn't affect performance and saves a lot of disk and link time.
        export CARGO_PROFILE_RELEASE_DEBUG=false
        export CC=clang-18 CXX=clang++-18 LLD=/usr/bin/ld.lld-18
        if [[ "$TARGET_ARCH" == aarch64 ]]; then
            # The prebuilt libwebrtc has SME code (rotate_sme.o) that needs
            # __arm_tpidr2_save. Upstream gets it from a newer libgcc_s (their
            # Ubuntu 20.04 setup adds a toolchain PPA); we link LLVM's
            # compiler-rt builtins statically instead, which also avoids
            # requiring a newer libgcc_s at runtime.
            builtins=$(dpkg -L libclang-rt-19-dev | grep '/linux/libclang_rt\.builtins-aarch64\.a$' || true)
            [[ -n "$builtins" && -f "$builtins" ]] || { echo "::error::compiler-rt 19 builtins not found"; exit 1; }
            for sym in __arm_tpidr2_save __arm_tpidr2_restore; do
                nm --defined-only "$builtins" 2>/dev/null | grep -E " [TW] ${sym}\$" >/dev/null \
                    || { echo "::error::$builtins does not define $sym"; exit 1; }
            done
            sed -i "s|^rustflags = \[\"-C\", \"target-cpu=${TARGET_CPU}\"\]$|rustflags = [\"-C\", \"target-cpu=${TARGET_CPU}\", \"-C\", \"link-arg=${builtins}\"]|" .cargo/bundle-config.toml
            grep -qF "link-arg=${builtins}" .cargo/bundle-config.toml \
                || { echo "::error::could not add compiler-rt to .cargo/bundle-config.toml"; exit 1; }
            tail -n 3 .cargo/bundle-config.toml
        fi
        ./script/bundle-linux --skip-sentry
        path="target/release/zed-linux-$(uname -m).tar.gz"
        ;;
    macos)
        ./script/bundle-mac "$TRIPLE"
        path="target/${TRIPLE}/release/Zed-${TARGET_ARCH}.dmg"
        ;;
    *)
        echo "::error::bundle.sh does not support $TARGET_OS"
        exit 1
        ;;
esac

{
    echo "path=zed/$path"
    echo "name=$(basename "$path")"
} >> "$GITHUB_OUTPUT"
