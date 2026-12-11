#!/bin/sh
# Installs net-merge from THIS copy of the repository (with local fixes, e.g. the extra internet-probe
# targets in internal/engine/probe.go for networks that block 1.1.1.1 and 8.8.8.8), on Linux:
#
#   sh install-local.sh
#
# 1. If net-merge is not installed yet, installs the official package first with ./install.sh, so the
#    menu entry, icons and package-manager setup are in place.
# 2. Builds net-merge from this source. Uses `go` if a new enough one is installed, otherwise downloads
#    Go into ~/.cache/net-merge-go (no root needed).
# 3. Replaces the installed binary with the build, gives it the network rights it needs (setcap),
#    and on apt systems holds the package so `apt upgrade` does not put the unfixed version back.
# 4. Starts the tray.
#
# Re-run it after changing the code. To go back to the official version: sudo apt-mark unhold net-merge
# && sudo apt install --reinstall net-merge (or uninstall everything with: sh install.sh uninstall).
set -eu

say() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf 'install-local: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

[ "$(uname -s)" = Linux ] || die "this script is for Linux (on macOS/Windows build with go build ./cmd/net-merge)"
repo=$(cd "$(dirname "$0")" && pwd)
[ -f "$repo/go.mod" ] && [ -d "$repo/cmd/net-merge" ] || die "run it from the net-merge repository"

if [ "$(id -u)" = 0 ]; then SUDO=
elif have sudo; then SUDO=sudo
elif have doas; then SUDO=doas
else die "run it as root, or install sudo"; fi

# ---- 1. the official package, for the desktop entry, icons and autostart
if ! have net-merge; then
    say "net-merge is not installed yet: installing the official package first"
    NET_MERGE_NO_START=1 sh "$repo/install.sh"
    hash -r 2>/dev/null || true
    have net-merge || PATH=$PATH:/usr/local/bin
fi
target=$(readlink -f "$(command -v net-merge)")

# ---- 2. Go: the installed one if it is new enough for go.mod, otherwise a private download
need=$(sed -n 's/^go \([0-9]*\.[0-9]*\).*/\1/p' "$repo/go.mod")
go_ok() { # go_ok GO_BINARY: true when it is at least the version go.mod asks for
    v=$("$1" env GOVERSION 2>/dev/null | sed 's/^go//') || return 1
    [ "$(printf '%s\n%s\n' "$need" "$v" | sort -V | head -1)" = "$need" ]
}
GO=
if have go && go_ok go; then
    GO=go
else
    gocache=${XDG_CACHE_HOME:-$HOME/.cache}/net-merge-go
    if [ -x "$gocache/go/bin/go" ] && go_ok "$gocache/go/bin/go"; then
        GO=$gocache/go/bin/go
    else
        case $(uname -m) in
            x86_64) garch=amd64 ;; aarch64|arm64) garch=arm64 ;; armv6l|armv7l|armv8l) garch=armv6l ;;
            i?86) garch=386 ;; riscv64) garch=riscv64 ;; ppc64le) garch=ppc64le ;; s390x) garch=s390x ;;
            loongarch64) garch=loong64 ;; *) die "no Go download for $(uname -m); install Go $need+ and re-run" ;;
        esac
        have curl || die "needs curl to download Go"
        gover=$(curl -fsSL 'https://go.dev/dl/?mode=json' | grep -o '"version": *"go[0-9.]*"' | head -1 | grep -o 'go[0-9.]*')
        [ -n "$gover" ] || die "could not find the latest Go version on go.dev"
        say "Downloading $gover ($garch) into $gocache"
        rm -rf "$gocache" && mkdir -p "$gocache"
        curl -fsSL "https://go.dev/dl/$gover.linux-$garch.tar.gz" | tar -xz -C "$gocache"
        GO=$gocache/go/bin/go
    fi
fi

# ---- 3. build
version=$(cd "$repo" && git describe --tags --always 2>/dev/null) || version=dev
version=${version#v}-local
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
say "Building net-merge $version with $("$GO" version | cut -d' ' -f3)"
(cd "$repo" && CGO_ENABLED=0 "$GO" build -trimpath -ldflags "-s -w -X main.version=$version" -o "$tmp/net-merge" ./cmd/net-merge)
"$tmp/net-merge" version >/dev/null || die "the build does not run"

# ---- 4. replace the installed binary
if pgrep -f 'net-merge tray' >/dev/null 2>&1; then
    say "Stopping the running tray"
    net-merge quit >/dev/null 2>&1 || true
    sleep 2
fi
say "Installing to $target"
$SUDO install -m 755 "$tmp/net-merge" "$target"
if have setcap; then
    $SUDO setcap cap_net_admin,cap_net_raw+ep "$target"
else
    say "setcap not found: install libcap, then run: sudo setcap cap_net_admin,cap_net_raw+ep $target"
fi
if have apt-mark && have dpkg && dpkg -s net-merge >/dev/null 2>&1; then
    $SUDO apt-mark hold net-merge >/dev/null
    say "Held the apt package so upgrades keep this build (undo: sudo apt-mark unhold net-merge)"
fi
say "Installed $("$target" version)"

# ---- 5. start the tray from a desktop session
if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && [ "$(id -u)" != 0 ]; then
    nohup "$target" tray >/dev/null 2>&1 &
    say "Started: look for the net-merge icon. Check the adapters with: net-merge status"
else
    say "Start it from your desktop session with: net-merge tray"
fi
