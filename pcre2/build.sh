#!/bin/bash
# pcre2 10.50, security update for LFS 13.1-systemd (which shipped 10.47)
# Fixes: sa-13.1-023, sa-13.1-047, and PCRE2's own advisories of 2026-12-15
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/pcre2.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=pcre2-10.50
TARBALL=$PKG.tar.bz2
URL=https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.50/pcre2-10.50.tar.bz2
SHA256=7fab184d17d8f24f52deb4eb3782af7484541913cbc75295c5d292b1cf9e1a1d
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/pcre2

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget -O "$TARBALL" "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr                       \
            --docdir=/usr/share/doc/$PKG        \
            --enable-unicode                    \
            --enable-jit                        \
            --enable-pcre2-16                   \
            --enable-pcre2-32                   \
            --enable-pcre2grep-libz             \
            --enable-pcre2grep-libbz2           \
            --enable-pcre2test-libreadline      \
            --disable-static
make -j"$(nproc)"
make -j"$(nproc)" check 2>&1 | tee "$KEEP/make-check.log"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# This replaces libraries in use, so check that existing programs can use them:
# same library names, and every function the current ones provide is still there
soname() { readelf -d "$1" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'; }
funcs()  { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
for l in libpcre2-8.so.0 libpcre2-16.so.0 libpcre2-32.so.0 libpcre2-posix.so.3; do
  OLD=/usr/lib/$l NEW=$STAGE/usr/lib/$l
  [ "$(soname $OLD)" = "$(soname "$NEW")" ] || { echo "$l: name changed, do not install"; exit 1; }
  [ -n "$(funcs "$NEW")" ]
  GONE=$(comm -23 <(funcs $OLD) <(funcs "$NEW"))
  [ -z "$GONE" ] || { echo "$l: functions removed, do not install:" $GONE; exit 1; }
done
# grep -P uses PCRE2: try it with the new library
[ "$(printf 'foo123\nbar\n' | LD_LIBRARY_PATH=$STAGE/usr/lib grep -oP '(?<=foo)\d+')" = 123 ]
echo "Compatibility checks passed"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
echo "  pushd $TOP/$PKG && sudo make install; popd"
