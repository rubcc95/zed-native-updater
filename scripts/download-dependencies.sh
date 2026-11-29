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
        # Ubuntu 20.04's CMake (3.16) is too old for some crates (wasmtime-c-api
        # needs 3.18); upstream's runners have a newer one. Only a build tool:
        # it doesn't change what the binaries need. 3.x: CMake 4 rejects the
        # old cmake_minimum_required of some vendored C libraries.
        cmake_version=3.31.12
        case "$(uname -m)" in
            x86_64) cmake_sha256=0dc2e9a6860f06bf10bd8fadc03e35d9eeb4df46e33763a7e480e987758f385c ;;
            aarch64) cmake_sha256=83f8fd91d2038a56556e1400390fcfe42f79602940c494f6c6f1cdae7f9e7f40 ;;
        esac
        cmake_archive="cmake-${cmake_version}-linux-$(uname -m).tar.gz"
        curl -fsSL --retry 3 -o "/tmp/$cmake_archive" \
            "https://github.com/Kitware/CMake/releases/download/v${cmake_version}/${cmake_archive}"
        echo "${cmake_sha256}  /tmp/$cmake_archive" | sha256sum -c -
        sudo tar -xzf "/tmp/$cmake_archive" -C /usr/local --strip-components=1
        rm "/tmp/$cmake_archive"
        hash -r
        cmake --version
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
