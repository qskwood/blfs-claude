#!/bin/bash
# xz-5.8.5, security update for LFS 13.1-systemd
# Fixes: sa-13.1-024 (medium), sa-13.1-174
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/xz.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
trap 'echo "xz: stopped at line $LINENO: do not install"' ERR
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=xz-5.8.5
TARBALL=$PKG.tar.xz
URL=https://github.com/tukaani-project/xz/releases/download/v5.8.5/xz-5.8.5.tar.xz
SHA256=753b33d20371fc0765e202763ef7771000b255fcb0b73951cf8c2baa86be47d2
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/xz

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr    \
            --disable-static \
            --docdir=/usr/share/doc/xz-5.8.5
make -j"$(nproc)"
make check 2>&1 | tee "$KEEP/test.log"
grep -qE '^# FAIL: +0' "$KEEP/test.log"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
SSHD_PID=
trap '[ -z "$SSHD_PID" ] || kill $SSHD_PID; rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Existing programs use this library, so check that nothing they need is gone
soname() { readelf -d "$1" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'; }
funcs()  { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
OLD=/usr/lib/liblzma.so.5 NEW=$STAGE/usr/lib/liblzma.so.5
[ "$(soname $OLD)" = "$(soname "$NEW")" ]
[ "$(funcs "$NEW" | wc -l)" -gt 5 ]
GONE=$(comm -23 <(funcs $OLD) <(funcs "$NEW"))
[ -z "$GONE" ] || { echo "Functions removed, do not install:" $GONE; exit 1; }
export LD_LIBRARY_PATH=$STAGE/usr/lib
"$STAGE/usr/bin/xz" --version | grep -q 'liblzma 5.8.5'
"$STAGE/usr/bin/xz" -T0 -c "$TOP/$PKG/ChangeLog" | LD_LIBRARY_PATH= /usr/bin/xz -dc | cmp - "$TOP/$PKG/ChangeLog"
LD_LIBRARY_PATH= /usr/bin/xz -c "$TOP/$PKG/ChangeLog" | "$STAGE/usr/bin/xz" -dc | cmp - "$TOP/$PKG/ChangeLog"
python3 -c 'import lzma; d = b"abc" * 99999; assert lzma.decompress(lzma.compress(d)) == d'
kmod --version > /dev/null
tar -tf "$TOP/$TARBALL" > /dev/null
unset LD_LIBRARY_PATH
echo "Compatibility checks passed: files made by the old and new versions, tar, Python and kmod"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  popd
EOF
