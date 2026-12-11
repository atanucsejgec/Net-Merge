#!/usr/bin/env bash
# Builds this fork's one-click Linux installer (Ubuntu/Debian, 64-bit Intel/AMD):
#   packaging/build-fix-deb.sh VERSION      e.g. 0.4.5-fix1  ->  dist/Net-Merge.deb
# The package is called net-merge-fix and replaces the official net-merge package, so that
# `apt upgrade` does not put the unfixed version back. Needs Go and dpkg-deb.
set -euo pipefail
v=${1:?usage: build-fix-deb.sh VERSION}
cd "$(dirname "$0")/.."
umask 022
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
chmod 755 "$d"
mkdir -p "$d"/DEBIAN "$d"/usr/{bin,share/applications,share/metainfo,share/icons,share/doc/net-merge-fix} dist

CGO_ENABLED=0 GOOS=linux GOARCH=amd64 "${GO:-go}" build -trimpath -ldflags "-s -w -X main.version=$v" \
    -o "$d/usr/bin/net-merge" ./cmd/net-merge
cp packaging/io.github.rohit267.net-merge.desktop "$d/usr/share/applications/"
cp packaging/io.github.rohit267.net-merge.metainfo.xml "$d/usr/share/metainfo/"
cp -r packaging/icons/hicolor "$d/usr/share/icons/"
cp LICENSE "$d/usr/share/doc/net-merge-fix/copyright"
cp THIRD-PARTY-NOTICES.md "$d/usr/share/doc/net-merge-fix/"
chmod -R u=rwX,go=rX "$d/usr"
chmod 755 "$d/usr/bin/net-merge"

cat > "$d/DEBIAN/control" <<CONTROL
Package: net-merge-fix
Version: ${v/-/+}
Architecture: amd64
Maintainer: Atanu Biswas <154270931+atanucsejgec@users.noreply.github.com>
Installed-Size: $(du -sk "$d/usr" | cut -f1)
Depends: libcap2-bin
Provides: net-merge
Conflicts: net-merge
Replaces: net-merge
Section: net
Priority: optional
Homepage: https://github.com/atanucsejgec/Net-Merge
Description: Use all your internet connections at once (unofficial fixed build)
 net-merge by Rohit Mahto spreads new connections over Wi-Fi, Ethernet and phone
 tethers. This build also works on networks that block 1.1.1.1 and 8.8.8.8.
 Official project: https://github.com/net-merge/net-merge
CONTROL
cat > "$d/DEBIAN/postinst" <<'POST'
#!/bin/sh
# Lets net-merge create its virtual adapter without running as root.
set -e
if [ "$1" = configure ]; then
    setcap cap_net_admin,cap_net_raw+ep /usr/bin/net-merge || echo "net-merge: setcap failed; run: sudo setcap cap_net_admin,cap_net_raw+ep /usr/bin/net-merge"
fi
POST
chmod 755 "$d/DEBIAN/postinst"
dpkg-deb -Zxz --root-owner-group --build "$d" dist/Net-Merge.deb
