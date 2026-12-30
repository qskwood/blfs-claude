#!/bin/bash
# libidn2 2.3.8, BLFS 13.1-systemd
# https://www.linuxfromscratch.org/blfs/view/stable-systemd/general/libidn2.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libidn2-2.3.8
TARBALL=$PKG.tar.gz
MD5=a8e113e040d57a523684e141970eea7a
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/libidn2

[ -e /usr/include/unistr.h ] || { echo "Install libunistring first"; exit 1; }

mkdir -p "$KEEP"
cd "$TOP"
echo "$MD5  $TARBALL" | md5sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr --disable-static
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
