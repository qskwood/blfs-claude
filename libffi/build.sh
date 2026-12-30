#!/bin/bash
# libffi-3.8.3, security update for LFS 13.1-systemd
# Fixes: sa-13.1-171 (medium), sa-13.1-140
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/libffi.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
trap 'echo "libffi: stopped at line $LINENO: do not install"' ERR
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libffi-3.8.3
TARBALL=$PKG.tar.gz
URL=https://github.com/libffi/libffi/releases/download/v3.8.3/libffi-3.8.3.tar.gz
SHA256=ec4eced49619165c5a18a66b00a0a501250e74eb1b0e7b6547c8beabf95a98e2
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/libffi

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr    \
            --disable-static \
            --with-gcc-arch=native
make -j"$(nproc)"
make check 2>&1 | tee "$KEEP/test.log"
grep -qE '^# of expected passes' "$KEEP/test.log"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
SSHD_PID=
trap '[ -z "$SSHD_PID" ] || kill $SSHD_PID; rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null 2>&1
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Existing programs use this library, so check that nothing they need is gone
soname() { readelf -d "$1" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'; }
funcs()  { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
OLD=/usr/lib/libffi.so.8 NEW=$STAGE/usr/lib/libffi.so.8
[ "$(soname $OLD)" = "$(soname "$NEW")" ]
[ "$(funcs "$NEW" | wc -l)" -gt 5 ]
GONE=$(comm -23 <(funcs $OLD) <(funcs "$NEW"))
[ -z "$GONE" ] || { echo "Functions removed, do not install:" $GONE; exit 1; }
export LD_LIBRARY_PATH=$STAGE/usr/lib
python3 -c 'from ctypes import *
libc, libm = CDLL("libc.so.6"), CDLL("libm.so.6")
libm.pow.restype, libm.pow.argtypes = c_double, (c_double, c_double)
assert libm.pow(2, 10) == 1024
F = CFUNCTYPE(c_int, POINTER(c_int), POINTER(c_int))      # C calling back into Python
a = (c_int * 5)(5, 1, 4, 2, 3)
libc.qsort(a, 5, sizeof(c_int), F(lambda x, y: x[0] - y[0]))
assert list(a) == [1, 2, 3, 4, 5]'
[ "$(trust list | grep -c '^pkcs11:')" -gt 50 ]
unset LD_LIBRARY_PATH
echo "Compatibility checks passed: Python's ctypes and p11-kit's certificate list"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  popd
EOF
