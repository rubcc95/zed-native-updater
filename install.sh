#!/usr/bin/env sh
set -eu

# Installs the zed-native-updater bootstrap build on Linux or macOS the same
# way as Zed's official install.sh (https://zed.dev/install.sh), and so over an
# official installation:
#
# - Linux: ~/.local/zed.app, ~/.local/bin/zed and the .desktop file.
# - macOS: /Applications/Zed.app and ~/.local/bin/zed.
#
# Settings and extensions are kept. Once running, Zed updates itself to the
# build for your CPU.
#
#   curl -fsSL https://raw.githubusercontent.com/rubcc95/zed-native-updater/main/install.sh | sh
#
# ZED_CHANNEL=nightly installs Zed Nightly instead, next to the stable one.
# ZED_BUNDLE_PATH=<tar.gz or dmg> installs a build already downloaded.

repository="${ZED_NATIVE_REPOSITORY:-rubcc95/zed-native-updater}"

main() {
    platform="$(uname -s)"
    arch="$(uname -m)"
    channel="${ZED_CHANNEL:-stable}"
    if [ -n "${TMPDIR:-}" ] && [ -d "${TMPDIR}" ]; then
        temp="$(mktemp -d "$TMPDIR/zed-XXXXXX")"
    else
        temp="$(mktemp -d "/tmp/zed-XXXXXX")"
    fi
    trap 'rm -rf "$temp"' EXIT

    # Bootstrap builds target the baseline of each architecture.
    case "$platform-$arch" in
        Linux-x86_64 | Linux-amd64) platform=linux target="linux-x86_64-x86-64" extension=tar.gz ;;
        Linux-aarch64 | Linux-arm64) platform=linux target="linux-aarch64-generic" extension=tar.gz ;;
        Darwin-arm64*) platform=macos target="macos-aarch64-apple-m1" extension=dmg ;;
        Darwin-x86*) platform=macos target="macos-x86_64-x86-64" extension=dmg ;;
        Linux-* | Darwin-*)
            echo "Unsupported architecture: $arch"
            exit 1
            ;;
        *)
            echo "This script is for Linux and macOS. On Windows, use the installer from"
            echo "https://github.com/$repository/releases"
            exit 1
            ;;
    esac

    case "$channel" in
        stable) suffix="" appid="dev.zed.Zed" ;;
        nightly) suffix="-nightly" appid="dev.zed.Zed-Nightly" ;;
        *)
            echo "Unsupported channel: $channel (use stable or nightly)"
            exit 1
            ;;
    esac

    if command -v curl >/dev/null 2>&1; then
        download() { command curl -fsSL "$@"; }
    elif command -v wget >/dev/null 2>&1; then
        download() { wget -qO- "$@"; }
    else
        echo "Could not find 'curl' or 'wget' in your path"
        exit 1
    fi

    archive="$temp/zed.$extension"
    if [ -n "${ZED_BUNDLE_PATH:-}" ]; then
        cp "$ZED_BUNDLE_PATH" "$archive"
    else
        url="$(asset_url || true)"
        if [ -z "$url" ]; then
            echo "No $channel build of zed-$target found in https://github.com/$repository/releases"
            exit 1
        fi
        echo "Downloading $url"
        download "$url" > "$archive"
    fi

    warn_other_installations
    "$platform"

    if [ "$(command -v zed)" = "$HOME/.local/bin/zed" ]; then
        echo "Zed has been installed. Run with 'zed'"
    else
        echo "To run Zed from your terminal, you must add ~/.local/bin to your PATH"
        echo "Run:"
        case "$SHELL" in
            *zsh)
                echo "   echo 'export PATH=\$HOME/.local/bin:\$PATH' >> ~/.zshrc"
                echo "   source ~/.zshrc"
                ;;
            *fish)
                echo "   fish_add_path -U $HOME/.local/bin"
                ;;
            *)
                echo "   echo 'export PATH=\$HOME/.local/bin:\$PATH' >> ~/.bashrc"
                echo "   source ~/.bashrc"
                ;;
        esac
        echo "To run Zed now, '~/.local/bin/zed'"
    fi
}

# The URL of the newest build of $target for $channel. Releases come newest
# first; a stable release may not have this build yet (it is built the first
# time someone needs it), so the newest one that has it is taken.
asset_url() {
    escaped_extension="$(echo "$extension" | sed 's/\./\\./g')"
    if [ "$channel" = stable ]; then
        download "https://api.github.com/repos/$repository/releases?per_page=30" \
            | grep -o "\"browser_download_url\": *\"[^\"]*/download/v[0-9.]*/zed-$target\.$escaped_extension\"" \
            | head -n 1 | sed 's/.*"\(https:[^"]*\)"$/\1/'
    else
        # Only the newest builds of each target are kept: take the highest number.
        download "https://api.github.com/repos/$repository/releases/tags/nightly" \
            | grep -o "\"browser_download_url\": *\"[^\"]*/zed-$target-nightly\.[0-9]*\.$escaped_extension\"" \
            | sed "s/.*\"\(https:[^\"]*-nightly\.\([0-9]*\)\.$escaped_extension\)\"\$/\2 \1/" \
            | sort -n | tail -n 1 | cut -d ' ' -f 2
    fi
}

linux() {
    # Check it before removing the installed Zed.
    tar -tzf "$archive" "zed$suffix.app/libexec/zed-editor" >/dev/null 2>&1 || {
        echo "The archive does not contain zed$suffix.app"
        exit 1
    }

    # Unpack
    rm -rf "$HOME/.local/zed$suffix.app"
    mkdir -p "$HOME/.local/zed$suffix.app"
    tar -xzf "$archive" -C "$HOME/.local/"

    zed_editor="$HOME/.local/zed$suffix.app/libexec/zed-editor"
    if [ -f "$zed_editor" ] && command -v ldd >/dev/null 2>&1; then
        missing="$(ldd "$zed_editor" 2>/dev/null | sed -n 's/^[[:space:]]*\(.*\) => not found$/\1/p')"
        if [ -n "$missing" ]; then
            echo "Warning: your system is missing libraries that Zed needs:"
            echo "$missing" | sed 's/^/    /'
            echo "Install them with your package manager, or Zed will fail to start."
        fi
    fi

    # Setup ~/.local directories
    mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications"

    # Link the binary
    ln -sf "$HOME/.local/zed$suffix.app/bin/zed" "$HOME/.local/bin/zed"

    # Copy .desktop file
    desktop_file_path="$HOME/.local/share/applications/${appid}.desktop"
    cp "$HOME/.local/zed$suffix.app/share/applications/${appid}.desktop" "${desktop_file_path}"
    sed -i "s|Icon=zed|Icon=$HOME/.local/zed$suffix.app/share/icons/hicolor/512x512/apps/zed.png|g" "${desktop_file_path}"
    sed -i "s|Exec=zed|Exec=$HOME/.local/zed$suffix.app/bin/zed|g" "${desktop_file_path}"
}

macos() {
    # Downloaded with curl, the app has no quarantine attribute, so Gatekeeper
    # doesn't stop it although it is only ad-hoc signed.
    hdiutil attach -quiet -nobrowse -readonly "$archive" -mountpoint "$temp/mount"
    app="$(cd "$temp/mount/" && echo *.app)"
    if [ ! -d "$temp/mount/$app/Contents/MacOS" ]; then
        hdiutil detach -quiet "$temp/mount"
        echo "The disk image does not contain Zed"
        exit 1
    fi
    echo "Installing $app"
    if [ -d "/Applications/$app" ]; then
        echo "Removing existing $app"
        rm -rf "/Applications/$app"
    fi
    ditto "$temp/mount/$app" "/Applications/$app"
    hdiutil detach -quiet "$temp/mount"

    mkdir -p "$HOME/.local/bin"
    # Link the binary
    ln -sf "/Applications/$app/Contents/MacOS/cli" "$HOME/.local/bin/zed"
}

# Zed installed by a package manager can't be replaced from here (Linux), or
# the package manager may put the official build back on its next upgrade
# (Homebrew).
warn_other_installations() {
    others=""
    if [ "$platform" = linux ]; then
        for path in /usr/bin/zed /usr/bin/zeditor /usr/bin/zedit /usr/local/bin/zed /usr/lib/zed /opt/zed; do
            if [ -e "$path" ]; then others="$others    $path\n"; fi
        done
        if command -v flatpak >/dev/null 2>&1 && flatpak info dev.zed.Zed >/dev/null 2>&1; then
            others="$others    Flatpak dev.zed.Zed\n"
        fi
        if command -v snap >/dev/null 2>&1 && snap list zed >/dev/null 2>&1; then
            others="$others    Snap zed\n"
        fi
        if [ -n "$others" ]; then
            echo "Warning: Zed is also installed by your package manager:"
            printf "$others"
            echo "That installation stays as it is; uninstall it to use only this one."
        fi
    else
        for caskroom in /opt/homebrew/Caskroom /usr/local/Caskroom; do
            if [ -d "$caskroom/zed" ] || [ -d "$caskroom/zed@preview" ] || [ -d "$caskroom/zed@nightly" ]; then
                others="yes"
            fi
        done
        if [ -n "$others" ]; then
            echo "Warning: Zed was installed with Homebrew, and 'brew upgrade' may put the official"
            echo "build back. To keep this one, run 'brew uninstall --cask zed' (it removes"
            echo "/Applications/Zed.app) and then this script again."
        fi
    fi
}

main "$@"
