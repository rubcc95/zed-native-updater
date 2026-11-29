#!/usr/bin/env bash
# Linux only, on the runner: starts the Ubuntu 20.04 container the build runs
# in, the system upstream builds its Linux releases on. Binaries link against
# its glibc 2.31 and the bundled libraries come from it, so the build needs
# no more from the user's system than the official one.
#
# The workspace and RUNNER_TEMP are mounted at the same paths, so steps,
# GITHUB_ENV and GITHUB_OUTPUT work unchanged. From the next step on,
# build-env/bash comes first in PATH and runs every bash step in the
# container (see that file).
set -euo pipefail

# Multi-arch index of ubuntu:20.04, pinned so the build system never changes
# on its own.
image=ubuntu:20.04@sha256:8feb4d8ca5354def3d8fce243717141ce31e2c428701f6682bd2fafe15388214
name=zed-build

for attempt in 1 2 3; do
    docker pull "$image" && break
    [[ $attempt == 3 ]] && exit 1
    sleep $((attempt * 10))
done

docker run --detach --name "$name" \
    --volume "$GITHUB_WORKSPACE:$GITHUB_WORKSPACE" \
    --volume "$RUNNER_TEMP:$RUNNER_TEMP" \
    --env DEBIAN_FRONTEND=noninteractive \
    --env PATH=/root/.cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    "$image" sleep infinity

in_env() {
    docker exec "$name" bash -euo pipefail -c "$1"
}

# What the runner has and the bundle scripts expect: they install the rest.
in_env 'apt-get update && apt-get install -y --no-install-recommends \
    sudo git curl wget ca-certificates lsb-release gnupg software-properties-common patch xz-utils'
in_env 'curl --proto "=https" --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain none'
# The checkouts belong to the runner's user, not to root.
in_env 'git config --global --add safe.directory "*"'
in_env 'grep PRETTY_NAME /etc/os-release; ldd --version | head -n 1'

echo "$(cd "$(dirname "$0")" && pwd)/build-env" >> "$GITHUB_PATH"
