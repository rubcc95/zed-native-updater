#!/usr/bin/env bash
# Uploads the asset to release v<version>, creating it if needed, and then
# commits its .json metadata to the `builds` branch. The metadata goes last:
# its presence signals that the build is ready. Keeping it out of the release
# leaves only the installers there.
set -euo pipefail

tag="v${VERSION}"
branch=builds
metadata_name=$(basename "$METADATA_FILE")
metadata_file=$(cd "$(dirname "$METADATA_FILE")" && pwd)/$metadata_name

if ! gh release view "$tag" --repo "$GITHUB_REPOSITORY" >/dev/null 2>&1; then
    # Another target may be creating it at the same time; if this fails, check
    # that it exists.
    gh release create "$tag" --repo "$GITHUB_REPOSITORY" \
        --title "Zed ${tag} (native builds)" \
        --notes "Official Zed ${tag} (https://github.com/zed-industries/zed/releases/tag/${tag}) with the zed-native-updater patch. Each zed-<os>-<arch>-<cpu> installer is built for that specific target-cpu." \
        || gh release view "$tag" --repo "$GITHUB_REPOSITORY" >/dev/null
fi

gh release upload "$tag" "$ASSET_FILE" --repo "$GITHUB_REPOSITORY" --clobber

remote="https://x-access-token:${GH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git"

# Other targets may push at the same time. They never touch the same file, so
# on a rejected push start again from the current branch.
for attempt in 1 2 3 4 5 6 7 8; do
    work=$(mktemp -d)
    if git ls-remote --exit-code --heads "$remote" "$branch" >/dev/null 2>&1; then
        git clone --quiet --depth 1 --branch "$branch" "$remote" "$work"
    else
        git -C "$work" init --quiet
        git -C "$work" checkout --quiet --orphan "$branch"
        git -C "$work" remote add origin "$remote"
    fi
    git -C "$work" config user.name "github-actions[bot]"
    git -C "$work" config user.email "41898282+github-actions[bot]@users.noreply.github.com"

    mkdir -p "$work/$tag"
    cp "$metadata_file" "$work/$tag/$metadata_name"
    git -C "$work" add "$tag/$metadata_name"
    if git -C "$work" diff --cached --quiet; then
        echo "$tag/$metadata_name is already up to date in $branch."
        rm -rf "$work"
        break
    fi
    git -C "$work" commit --quiet -m "${metadata_name%.json} ${tag}"

    if git -C "$work" push --quiet origin "HEAD:refs/heads/$branch"; then
        rm -rf "$work"
        echo "Metadata: ${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/blob/${branch}/${tag}/${metadata_name}"
        break
    fi
    rm -rf "$work"
    if [[ $attempt == 8 ]]; then
        echo "::error::could not push the metadata to the $branch branch"
        exit 1
    fi
    echo "Push to $branch rejected, retrying ($attempt)..."
    sleep $((attempt * 3))
done

echo "Published: ${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/releases/tag/${tag}"
