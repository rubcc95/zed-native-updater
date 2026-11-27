#!/usr/bin/env bash
# Uploads the asset to its release (v<version> or nightly), creating it if
# needed, and then commits its .json metadata to the `builds` branch. The
# metadata goes last: its presence signals that the build is ready. Keeping it
# out of the release leaves only the installers there.
set -euo pipefail

tag=$RELEASE_TAG
branch=builds
asset_name=$(basename "$ASSET_FILE")
metadata_file=$(cd "$(dirname "$METADATA_FILE")" && pwd)/$(basename "$METADATA_FILE")

if ! gh release view "$tag" --repo "$GITHUB_REPOSITORY" >/dev/null 2>&1; then
    if [[ "$CHANNEL" == nightly ]]; then
        create_args=(--title "Zed Nightly (native builds)" --prerelease --latest=false
            --notes "Official Zed Nightly with the zed-native-updater patch. Each zed-<os>-<arch>-<cpu>-nightly.<n> installer is built for that specific target-cpu from nightly build <n>; only the latest builds of each target are kept.")
    else
        create_args=(--title "Zed ${tag} (native builds)"
            --notes "Official Zed ${tag} (https://github.com/zed-industries/zed/releases/tag/${tag}) with the zed-native-updater patch. Each zed-<os>-<arch>-<cpu> installer is built for that specific target-cpu.")
    fi
    # Another target may be creating it at the same time; if this fails, check
    # that it exists.
    gh release create "$tag" --repo "$GITHUB_REPOSITORY" "${create_args[@]}" \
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

    mkdir -p "$work/$(dirname "$METADATA_PATH")"
    cp "$metadata_file" "$work/$METADATA_PATH"
    git -C "$work" add "$METADATA_PATH"
    if git -C "$work" diff --cached --quiet; then
        echo "$METADATA_PATH is already up to date in $branch."
        rm -rf "$work"
        break
    fi
    git -C "$work" commit --quiet -m "${asset_name} (${CHANNEL} v${VERSION})"

    if git -C "$work" push --quiet origin "HEAD:refs/heads/$branch"; then
        rm -rf "$work"
        echo "Metadata: ${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/blob/${branch}/${METADATA_PATH}"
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

# Nightly assets pile up in a single release: keep the two newest of this
# target. The previous one stays for clients that still see the old metadata
# (raw.githubusercontent.com caches it for a few minutes) or are downloading it.
if [[ "$CHANNEL" == nightly && "$asset_name" =~ ^(.+)-nightly\.[0-9]+\.(.+)$ ]]; then
    prefix=${BASH_REMATCH[1]}
    extension=${BASH_REMATCH[2]}
    gh release view "$tag" --repo "$GITHUB_REPOSITORY" --json assets --jq '.assets[].name' \
        | while read -r name; do
            if [[ "$name" == "${prefix}-nightly."* && "$name" =~ ^.+-nightly\.([0-9]+)\.(.+)$ \
                  && "${name%-nightly.*}" == "$prefix" && "${BASH_REMATCH[2]}" == "$extension" ]]; then
                echo "${BASH_REMATCH[1]} $name"
            fi
        done \
        | sort -rn | tail -n +3 | while read -r _ old; do
            echo "Deleting old nightly asset $old"
            gh release delete-asset "$tag" "$old" --repo "$GITHUB_REPOSITORY" --yes || true
        done
fi

echo "Published: ${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/releases/tag/${tag}"
