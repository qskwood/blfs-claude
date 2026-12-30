#!/bin/bash
# libunistring 1.4.2, BLFS 13.1-systemd
# https://www.linuxfromscratch.org/blfs/view/stable-systemd/general/libunistring.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libunistring-1.4.2
TARBALL=$PKG.tar.xz
MD5=e033195d90d0803063f3fecc77148124
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/libunistring

mkdir -p "$KEEP"
cd "$TOP"
echo "$MD5  $TARBALL" | md5sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr    \
            --disable-static \
            --docdir=/usr/share/doc/$PKG
make -j"$(nproc)"
make -j"$(nproc)" check 2>&1 | tee "$KEEP/make-check.log"

# Trial install into a temporary folder, only to record the file list
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
echo "  pushd $TOP/$PKG && sudo make install; popd"
