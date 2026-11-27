#!/usr/bin/env bash
# Regenerates patches/0001-native-auto-update.patch from .work/zed.
#
# Usage (from the repo root):
#   bash scripts/regenerate-patch.sh            # patch from the current changes in .work/zed
#   bash scripts/regenerate-patch.sh 1.31.0     # moves .work/zed to v1.31.0 and applies the
#                                               # current patch (or leaves conflicts to resolve)
#   bash scripts/regenerate-patch.sh nightly    # same, with the current upstream nightly
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
work="$repo_root/.work/zed"
patch_file="$repo_root/patches/0001-native-auto-update.patch"
# Only the paths touched by the patch are included, nothing else from the checkout.
paths=(crates/auto_update)

if [[ $# -ge 1 ]]; then
    if [[ $1 == nightly ]]; then ref=nightly; else ref="v$1"; fi
    if [[ ! -d "$work/.git" ]]; then
        git clone --depth 1 --branch "$ref" https://github.com/zed-industries/zed "$work"
    else
        git -C "$work" stash push --include-untracked -- "${paths[@]}" || true
        # --force: the nightly tag moves.
        git -C "$work" fetch --force --depth 1 origin tag "$ref"
        git -C "$work" checkout --force "$ref"
    fi
    if git -C "$work" apply --3way "$patch_file"; then
        echo "Patch applied to $ref. Review and build it, then run again without arguments."
    else
        echo "There are conflicts in $work: resolve them and run again without arguments." >&2
        exit 1
    fi
    exit 0
fi

# Diff against HEAD (the upstream tag), not the index: anything staged in the
# checkout would otherwise be left out of the patch.
git -C "$work" add --intent-to-add -- "${paths[@]}"
git -C "$work" diff HEAD --binary -- "${paths[@]}" > "$patch_file"
echo "Generated $patch_file ($(wc -l < "$patch_file") lines) against $(git -C "$work" describe --tags)"
