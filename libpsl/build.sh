#!/bin/bash
# libpsl 0.23.3, BLFS 13.1-systemd
# https://www.linuxfromscratch.org/blfs/view/stable-systemd/basicnet/libpsl.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libpsl-0.23.3
TARBALL=$PKG.tar.gz
MD5=596df43f3c2a8f1d4a677b032ccbc820
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/libpsl

pkgconf --exists libidn2 || { echo "Install libidn2 first"; exit 1; }

mkdir -p "$KEEP"
cd "$TOP"
echo "$MD5  $TARBALL" | md5sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

mkdir build
cd build
meson setup --prefix=/usr --buildtype=release
ninja
ninja test 2>&1 | tee "$KEEP/test.log"

# Trial install into a temporary folder, only to record the file list
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DESTDIR="$STAGE" ninja install
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
echo "  pushd $TOP/$PKG/build && sudo ninja install; popd"
