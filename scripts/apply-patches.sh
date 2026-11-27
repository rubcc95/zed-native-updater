#!/usr/bin/env bash
# Applies the patches to the Zed checkout. First with git apply (exact); if
# upstream moved lines around, falls back to patch with some fuzz. If that
# fails too, the build fails and the patch must be regenerated (see README).
set -euo pipefail

zed_dir=$1
patches_dir=$(cd "$2" && pwd)

cd "$zed_dir"
shopt -s nullglob
patches=("$patches_dir"/*.patch)
(( ${#patches[@]} > 0 )) || { echo "::error::no patches found in $patches_dir"; exit 1; }

for patch_file in "${patches[@]}"; do
    name=$(basename "$patch_file")
    if git apply --check "$patch_file" 2>/dev/null; then
        git apply "$patch_file"
        echo "Applied (exact): $name"
    elif patch -p1 --dry-run --fuzz=3 --forward < "$patch_file" >/dev/null; then
        patch -p1 --fuzz=3 --forward --no-backup-if-mismatch < "$patch_file"
        echo "::warning::$name applied with fuzz; consider regenerating it for this version"
    else
        git apply --check --verbose "$patch_file" || true
        echo "::error::$name does not apply to $(git describe --tags 2>/dev/null || git rev-parse HEAD). The patch must be updated."
        exit 1
    fi
done

{
    echo "PATCH_SHA256=$(cat "${patches[@]}" | sha256sum | cut -d' ' -f1)"
} >> "$GITHUB_ENV"
