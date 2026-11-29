#!/usr/bin/env bash
# Linux and macOS part of "Check against official build" (check-abi.ps1 is
# the Windows one). Compares the bundle (BUNDLE_PATH) with the official build
# of the same version (official/, from "Download official build") and fails
# if ours needs anything from the user's system that the official one
# doesn't: a library, a newer symbol version or a newer OS. What the bundle
# ships itself (lib/ on Linux) doesn't count.
#
# Runs on the runner, from the workspace root.
set -euo pipefail
# The output of readelf, otool... is parsed.
export LC_ALL=C

errors=0
fail() {
    echo "::error::$1"
    errors=$((errors + 1))
}

official=$(find official -maxdepth 1 -type f -print -quit)
[[ -n "$official" ]] || { echo "::error::no official build in official/"; exit 1; }
[[ -f "$BUNDLE_PATH" ]] || { echo "::error::bundle $BUNDLE_PATH does not exist"; exit 1; }
work=$(mktemp -d "${RUNNER_TEMP:-/tmp}/abi.XXXXXX")
# Readable by the unprivileged user of the clean-system check.
chmod 755 "$work"
echo "Ours:     $BUNDLE_PATH"
echo "Official: $official"

# `a <= b` for versions like 2.31 or 3.4.29.
version_le() {
    [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n 1)" == "$1" ]]
}

# Requirements file lines: "<kind> <name> <version>"; checks that ours (file
# $1) asks for nothing beyond official (file $2). For each kind and name, the
# highest version ours needs must be at most the highest official one.
# Versions that aren't numbers (GLIBC_PRIVATE...) must be in official as is.
compare_requirements() {
    local ours=$1 official=$2 kind name version max
    while read -r kind name version; do
        if ! awk -v k="$kind" -v n="$name" '$1 == k && $2 == n { found = 1 } END { exit !found }' "$official"; then
            fail "ours needs $kind $name ($version), the official build doesn't"
            continue
        fi
        [[ "$version" == - ]] && continue
        if [[ ! "$version" =~ ^([A-Za-z_]*)([0-9][0-9.]*)$ ]]; then
            grep -qxF "$kind $name $version" "$official" \
                || fail "ours needs $name $version, the official build doesn't"
            continue
        fi
        local prefix=${BASH_REMATCH[1]} number=${BASH_REMATCH[2]}
        max=$(awk -v k="$kind" -v n="$name" -v p="$prefix" '$1 == k && $2 == n && index($3, p) == 1 {
                v = substr($3, length(p) + 1); if (v ~ /^[0-9][0-9.]*$/) print v }' "$official" | sort -V | tail -n 1)
        if [[ -z "$max" ]]; then
            fail "ours needs $name $version, the official build needs no ${prefix:-version} of it"
        elif ! version_le "$number" "$max"; then
            fail "ours needs $name $version, the official build at most ${prefix}${max}"
        fi
    done < <(sort -u "$ours")
}

# --- Linux -------------------------------------------------------------------

elf_files() {
    find "$1" -type f | while read -r file; do
        if [[ "$(head -c 4 "$file" | od -An -c | tr -d ' ')" == '177ELF' ]]; then
            echo "$file"
        fi
    done
}

# What an extracted zed*.app needs from the system, one "<kind> <name>
# <version>" per line: `needed <soname> -` and `symbol <soname> <version>`.
linux_requirements() {
    local app=$1 bundled file
    bundled=$(ls "$app/lib" 2>/dev/null || true)
    is_bundled() { grep -qxF "$1" <<<"$bundled"; }
    elf_files "$app" | while read -r file; do
        readelf -d --wide "$file" | awk '/\(NEEDED\)/ { gsub(/[\[\]]/, "", $NF); print $NF }' \
            | while read -r soname; do
                is_bundled "$soname" || echo "needed $soname -"
            done
        readelf -V --wide "$file" | awk '
            /^Version needs section/ { n = 1; next }
            /^Version (symbols|definition) section/ { n = 0 }
            n && /File:/ { for (i = 1; i <= NF; i++) if ($i == "File:") f = $(i + 1) }
            n && /Name:/ { for (i = 1; i <= NF; i++) if ($i == "Name:") print f, $(i + 1) }' \
            | while read -r soname version; do
                if is_bundled "$soname"; then
                    # Satisfied by a bundled library, which must provide it.
                    readelf -V --wide "$app/lib/$soname" | grep "Name: ${version}\$" >/dev/null \
                        || echo "broken $soname $version"
                else
                    echo "symbol $soname $version"
                fi
            done
    done
}

interpreter() {
    readelf -l --wide "$1" | sed -n 's/.*\[Requesting program interpreter: \(.*\)\]/\1/p'
}

check_linux() {
    mkdir -p "$work/ours" "$work/official"
    tar -xzf "$BUNDLE_PATH" -C "$work/ours"
    tar -xzf "$official" -C "$work/official"
    local app_name
    app_name=$(cd "$work/official" && ls -d zed*.app)
    [[ -d "$work/ours/$app_name" ]] || { echo "::error::the bundle has no $app_name, like the official one"; exit 1; }
    local ours="$work/ours/$app_name" off="$work/official/$app_name"

    linux_requirements "$ours" | sort -u > "$work/ours.req"
    linux_requirements "$off" | sort -u > "$work/official.req"
    if grep '^broken ' "$work/ours.req"; then
        fail "bundled libraries don't provide the symbol versions above"
    fi
    grep -v '^broken ' "$work/ours.req" > "$work/ours.sys" || true
    echo "--- System requirements (ours):"
    cat "$work/ours.sys"
    compare_requirements "$work/ours.sys" "$work/official.req"

    local bin
    for bin in bin/zed libexec/zed-editor; do
        [[ "$(interpreter "$ours/$bin")" == "$(interpreter "$off/$bin")" ]] \
            || fail "$bin: interpreter $(interpreter "$ours/$bin"), official $(interpreter "$off/$bin")"
    done

    # On the oldest system the official build supports, without anything
    # installed: ours can't miss anything more than official does.
    local image=ubuntu:20.04@sha256:8feb4d8ca5354def3d8fce243717141ce31e2c428701f6682bd2fafe15388214
    echo "--- In a clean $image:"
    docker run --rm --user 65534:65534 --env HOME=/tmp \
        --volume "$work:/abi:ro" "$image" bash -c '
            missing() {
                cd "/abi/$1/'"$app_name"'"
                for file in bin/zed libexec/zed-editor lib/*; do
                    ldd "$file" 2>&1 | grep "not found" | sed -e "s/ *(required by .*)//" -e "s|^.*: \(/[^:]*: version\)|\1|"
                done | sed "s/^[[:space:]]*//" | sort -u
            }
            missing official > /tmp/official.missing
            missing ours > /tmp/ours.missing
            echo "Missing from a clean system (official): $(tr "\n" " " < /tmp/official.missing)"
            new=$(comm -23 /tmp/ours.missing /tmp/official.missing)
            if [[ -n "$new" ]]; then
                echo "::error::missing for ours only: $new"
                exit 1
            fi
            "/abi/ours/'"$app_name"'/bin/zed" --version' \
        > "$work/clean.log" 2>&1 || fail "check in a clean Ubuntu 20.04 failed (log below)"
    cat "$work/clean.log"
    grep -qF "${VERSION%%+*}" "$work/clean.log" || fail "zed --version did not report ${VERSION%%+*}"
}

# --- macOS -------------------------------------------------------------------

# What an .app needs from the system: `strong|weak <dylib> <compatibility
# version>` and `minos macos <version>`. Paths inside the bundle don't count.
macos_requirements() {
    local app=$1 file
    find "$app" -type f | while read -r file; do
        [[ "$(file -b "$file")" == Mach-O* ]] || continue
        otool -l "$file" | awk '
            /cmd LC_LOAD_DYLIB$/ || /cmd LC_REEXPORT_DYLIB$/ { t = "strong" }
            /cmd LC_LOAD_WEAK_DYLIB$/ || /cmd LC_LAZY_LOAD_DYLIB$/ { t = "weak" }
            t && $1 == "name" { name = $2 }
            t && $1 == "compatibility" { if (name !~ /^@/) print t, name, $3; t = "" }
            /cmd LC_BUILD_VERSION$/ { b = 1 }
            b && $1 == "minos" { print "minos", "macos", $2; b = 0 }
            /cmd LC_VERSION_MIN_MACOSX$/ { v = 1 }
            v && $1 == "version" { print "minos", "macos", $2; v = 0 }'
    done
    local plist_min
    plist_min=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$app/Contents/Info.plist" 2>/dev/null || true)
    [[ -n "$plist_min" ]] && echo "minos macos $plist_min"
    return 0
}

check_macos() {
    mkdir -p "$work/ours" "$work/official"
    hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$work/ours" "$BUNDLE_PATH" >/dev/null
    hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$work/official" "$official" >/dev/null
    trap 'hdiutil detach "$work/ours" >/dev/null || true; hdiutil detach "$work/official" >/dev/null || true' EXIT
    local ours off
    off=$(find "$work/official" -maxdepth 1 -name '*.app' -print -quit)
    ours="$work/ours/$(basename "$off")"
    [[ -d "$ours" ]] || { echo "::error::the bundle has no $(basename "$off"), like the official one"; exit 1; }

    macos_requirements "$ours" | sort -u > "$work/ours.req"
    macos_requirements "$off" | sort -u > "$work/official.req"
    echo "--- System requirements (ours):"
    cat "$work/ours.req"
    # A weak dylib of ours is fine if official links it at all; a strong one
    # only if official links it strongly too.
    grep '^strong ' "$work/official.req" | sed 's/^strong /weak /' >> "$work/official.req" || true
    compare_requirements "$work/ours.req" "$work/official.req"

    local main="Contents/MacOS/zed"
    [[ "$(lipo -archs "$ours/$main")" == "$(lipo -archs "$off/$main")" ]] \
        || fail "$main: architectures $(lipo -archs "$ours/$main"), official $(lipo -archs "$off/$main")"
    "$ours/Contents/MacOS/cli" --version || fail "cli --version failed"
}

case "$TARGET_OS" in
    linux) check_linux ;;
    macos) check_macos ;;
    *) echo "::error::check-abi.sh does not support $TARGET_OS"; exit 1 ;;
esac

if ((errors)); then
    echo "::error::the build needs more from the system than the official one ($errors problems above)"
    exit 1
fi
echo "OK: needs nothing from the system that the official build doesn't."
