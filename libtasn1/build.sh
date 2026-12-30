#!/bin/bash
# libtasn1 4.21.0, BLFS 13.1-systemd
# https://www.linuxfromscratch.org/blfs/view/stable-systemd/general/libtasn1.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libtasn1-4.21.0
TARBALL=$PKG.tar.gz
MD5=2ee1d9f3aa66f1e308c46a283aa9a8c2
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/libtasn1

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
make DESTDIR="$STAGE" -C doc/reference install-data-local
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  sudo make -C doc/reference install-data-local
  popd
EOF
