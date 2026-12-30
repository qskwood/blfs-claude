#!/bin/bash
# nghttp2 1.72.0 (library only), HTTP/2 support for curl
# https://www.linuxfromscratch.org/blfs/view/systemd/basicnet/nghttp2.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "nghttp2: stopped at line $LINENO: do not install"' ERR
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=nghttp2-1.72.0
TARBALL=$PKG.tar.xz
URL=https://github.com/nghttp2/nghttp2/releases/download/v1.72.0/$TARBALL
SHA256=19c0d906518f5bdd83d15a682380c5feada51af719ba80060d0d8b770ee7ef6e
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/nghttp2}

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr     \
            --disable-static  \
            --enable-lib-only \
            --docdir=/usr/share/doc/$PKG
make -j"$(nproc)"
make check 2>&1 | tee "$KEEP/make-check.log"
grep -qE '^# PASS: +[1-9]' "$KEEP/make-check.log"

# Trial install into a temporary folder, for the file list
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"
[ -s "$STAGE/usr/lib/libnghttp2.so" ]

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  popd
EOT
