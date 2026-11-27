#!/usr/bin/env bash
# Adds target-cpu only for the triple of the final binary.
#
# - RUSTFLAGS is not used: it would replace the rustflags from
#   .cargo/config.toml (crt-static, tokio_unstable...) and the bundle scripts
#   refuse to run with it set.
# - Cargo joins the rustflags from [target.<triple>] and [target.'cfg(..)'].
# - When building with --target, build scripts and proc-macros (which run on
#   the runner) don't get the flag, so we can build for a CPU with instructions
#   the runner lacks.
set -euo pipefail

config="$1/.cargo/bundle-config.toml"

if grep -qF "[target.${TRIPLE}]" "$config"; then
    echo "::error::$config already defines [target.${TRIPLE}]; this script needs to be adapted"
    exit 1
fi

cat >> "$config" <<EOF

[target.${TRIPLE}]
rustflags = ["-C", "target-cpu=${TARGET_CPU}"]
EOF

echo "Appended to $config:"
tail -n 3 "$config"
