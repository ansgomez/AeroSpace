#!/usr/bin/env bash
# Builds AeroSpace from this checkout and swaps it in for /Applications/AeroSpace.app and the
# `aerospace` CLI, without losing control of windows. `./install-local.sh --restore` puts the
# previous install back. See "Swapping in a local build" in dev-docs/development.md.
#
# Why it is careful:
# 1. macOS ties the Accessibility grant to the app's code signature. An ad-hoc signature changes on
#    every build, so every rebuild would need a new grant. This script signs with a stable identity
#    ($SIGN_IDENTITY, else the first "Apple Development" certificate) and refuses to sign ad-hoc.
#    One grant then survives rebuilds; changing signers (e.g. Homebrew build <-> this one) needs one.
# 2. When AeroSpace stops, windows of invisible workspaces stay parked in a screen corner, and an
#    AeroSpace without the Accessibility grant can't bring them back (System Settings itself may be
#    stuck on a hidden workspace). So the running AeroSpace is first told `enable off`, which puts
#    every window back on screen, and only then quit.
set -euo pipefail
cd "$(dirname "$0")"

app=/Applications/AeroSpace.app
cli=/opt/homebrew/bin/aerospace
backup_dir=.backup
restore=0
while test $# -gt 0; do
    case $1 in
        --restore) restore=1; shift ;;
        *) echo "Unknown option $1" >&2; exit 1 ;;
    esac
done

server_up() { "$cli" list-workspaces --focused >/dev/null 2>&1; }

safe_quit() {
    if server_up; then
        echo "==> enable off (puts every window back on screen)"
        "$cli" enable off || true
        sleep 1
    elif pgrep -x AeroSpace >/dev/null; then
        echo "AeroSpace is running but not answering, so its hidden windows can't be brought back." >&2
        echo "Use its menu-bar Quit (it restores windows), then run this again." >&2
        exit 1
    fi
    osascript -e 'tell application id "bobko.aerospace" to quit' >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do
        pgrep -x AeroSpace >/dev/null || return 0
        sleep 0.5
    done
    echo "AeroSpace is still running; quit it from its menu bar and run this again." >&2
    exit 1
}

wait_for_server() {
    echo "==> waiting for AeroSpace. If macOS asks, allow it in"
    echo "    System Settings > Privacy & Security > Accessibility (remove old AeroSpace entries first)"
    for _ in $(seq 1 120); do
        if server_up; then
            "$cli" --version
            return 0
        fi
        sleep 1
    done
    echo "AeroSpace isn't answering yet; it starts by itself once Accessibility is allowed." >&2
}

if test $restore = 1; then
    test -d "$backup_dir/AeroSpace.app.bak" || { echo "No backup in $backup_dir" >&2; exit 1; }
    safe_quit
    rm -rf "$app"
    mv "$backup_dir/AeroSpace.app.bak" "$app"
    if test -f "$backup_dir/aerospace-cli-symlink-target.txt"; then
        ln -sf "$(cat "$backup_dir/aerospace-cli-symlink-target.txt")" "$cli"
    elif test -f "$backup_dir/aerospace-cli.bak"; then
        cp "$backup_dir/aerospace-cli.bak" "$cli"
    fi
    open "$app"
    wait_for_server
    exit 0
fi

identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')}"
if test -z "$identity" || test "$identity" = "-"; then
    echo "No stable signing identity (set SIGN_IDENTITY or add an Apple Development certificate)." >&2
    echo "An ad-hoc signed AeroSpace would lose its Accessibility grant on every rebuild." >&2
    exit 1
fi

echo "==> building (release, arm64, 3 jobs)"
log_dir="$(mktemp -d)"
trap 'git checkout -- Sources/Common/gitHashGenerated.swift Sources/Common/versionGenerated.swift xcode/AeroSpace.xcodeproj/project.pbxproj 2>/dev/null || true' EXIT
./generate.sh --build-version "0.0.0-local" --codesign-identity - --generate-git-hash > "$log_dir/generate.log" 2>&1
swift build -c release --arch arm64 -j 3 --product aerospace > "$log_dir/cli.log" 2>&1 \
    || { tail -20 "$log_dir/cli.log"; exit 1; }
(cd xcode && xcodebuild clean build -scheme AeroSpace -destination "generic/platform=macOS" \
    -configuration Release -derivedDataPath .xcode-build -jobs 3 ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
    > "$log_dir/xcodebuild.log" 2>&1) || { grep -E 'error:' "$log_dir/xcodebuild.log" | head -20; exit 1; }

rm -rf .release && mkdir .release
cp -R xcode/.xcode-build/Build/Products/Release/AeroSpace.app .release/
cp "$(swift build -c release --arch arm64 --show-bin-path)/aerospace" .release/

echo "==> signing with $identity"
codesign --force --sign "$identity" --timestamp=none --entitlements resources/AeroSpace.entitlements .release/AeroSpace.app
codesign --force --sign "$identity" --timestamp=none .release/aerospace
codesign --verify --deep --strict .release/AeroSpace.app

mkdir -p "$backup_dir"
if ! test -d "$backup_dir/AeroSpace.app.bak" && test -d "$app"; then
    echo "==> keeping the current install in $backup_dir (./install-local.sh --restore puts it back)"
    cp -R "$app" "$backup_dir/AeroSpace.app.bak"
    if test -L "$cli"; then
        readlink "$cli" > "$backup_dir/aerospace-cli-symlink-target.txt"
    elif test -f "$cli"; then
        cp "$cli" "$backup_dir/aerospace-cli.bak"
    fi
fi

safe_quit
echo "==> installing"
rm -rf "$app"
ditto .release/AeroSpace.app "$app"
rm -f "$cli"
cp .release/aerospace "$cli"
open "$app"
wait_for_server
