#!/usr/bin/env bash
# Installs the system packages and tools the bundle scripts need and the runner
# lacks. Run from the Zed checkout.
set -euo pipefail

case "$TARGET_OS" in
    linux)
        [[ -f /.dockerenv ]] || { echo "::error::not running in the build container (start-build-env.sh)"; exit 1; }
        # First: on Ubuntu 20.04 script/linux installs clang-18 and lld-18,
        # which only apt.llvm.org has.
        wget -q https://apt.llvm.org/llvm.sh
        sudo bash llvm.sh 18
        ./script/linux
        if [[ "$TARGET_ARCH" == aarch64 ]]; then
            # For the compiler-rt builtins, see bundle.sh. The SME routines are
            # only in compiler-rt >= 19: the LLVM 18 jammy packages don't ship
            # them, so we take only libclang-rt-19-dev and keep clang-18 as the
            # compiler.
            echo "deb http://apt.llvm.org/$(lsb_release -cs)/ llvm-toolchain-$(lsb_release -cs)-19 main" \
                | sudo tee /etc/apt/sources.list.d/llvm-19.list > /dev/null
            sudo apt-get update
            sudo apt-get install -y libclang-rt-19-dev
        fi
        ./script/download-wasi-sdk
        ;;
    windows)
        # Inno Setup builds the installer used by the auto-updater.
        if [[ ! -f "/c/Program Files (x86)/Inno Setup 6/ISCC.exe" ]]; then
            choco install innosetup -y --no-progress
        fi
        ;;
    *)
        echo "Nothing to download on $TARGET_OS."
        ;;
esac
