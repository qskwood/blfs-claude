#!/bin/bash
# expat 2.11.0, security update for LFS 13.1-systemd (which shipped 2.8.3)
# Fixes: sa-13.1-022, -045 (critical), -064, -103, -139
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/expat.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=expat-2.11.0
TARBALL=$PKG.tar.xz
URL=https://github.com/libexpat/libexpat/releases/download/R_2_11_0/$TARBALL
SHA256=61e7614b602201c28a189dafee78f5bceaee192bbde46a930752ff09cf5542fa
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/expat

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr    \
            --disable-static \
            --docdir=/usr/share/doc/$PKG
make -j"$(nproc)"
make -j"$(nproc)" check 2>&1 | tee "$KEEP/make-check.log"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install
install -v -m644 doc/*.{html,css} "$STAGE/usr/share/doc/$PKG"
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# This replaces a library in use, so check that existing programs can use it:
# same library name, and every function the current one provides is still there
soname() { readelf -d "$1" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'; }
funcs()  { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
OLD=/usr/lib/libexpat.so.1
NEW=$STAGE/usr/lib/libexpat.so.1
[ "$(soname $OLD)" = "$(soname "$NEW")" ] || { echo "Library name changed: do not install"; exit 1; }
[ -n "$(funcs "$NEW")" ]
GONE=$(comm -23 <(funcs $OLD) <(funcs "$NEW"))
[ -z "$GONE" ] || { echo "Functions removed, do not install:" $GONE; exit 1; }
LD_LIBRARY_PATH=$STAGE/usr/lib python3 -c '
import pyexpat, xml.etree.ElementTree as E
assert pyexpat.EXPAT_VERSION == "expat_2.11.0", pyexpat.EXPAT_VERSION
assert E.fromstring("<a><b>ok</b></a>").find("b").text == "ok"'
LD_LIBRARY_PATH=$STAGE/usr/lib dbus-daemon --version > /dev/null
echo "Compatibility checks passed"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  sudo install -v -m644 doc/*.{html,css} /usr/share/doc/$PKG
  popd
Then reboot, so running programs switch to the new version.
EOF
