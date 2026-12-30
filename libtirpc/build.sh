#!/bin/bash
# libtirpc 1.3.8, needed by lsof
# https://www.linuxfromscratch.org/blfs/view/systemd/basicnet/libtirpc.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "libtirpc: stopped at line $LINENO: do not install"' ERR
stop() { echo "libtirpc: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libtirpc-1.3.8
TARBALL=$PKG.tar.bz2
URL=https://downloads.sourceforge.net/libtirpc/$TARBALL
SHA256=8839959bfcc7a0f4c609d8e4f53f1c67ae33de23775ec35beb39ff15adf11920
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/libtirpc}
JOBS=$(nproc)

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
# An interrupted test run can leave read-only folders behind
[ ! -d "$PKG" ] || chmod -R u+w "$PKG" 2> /dev/null || true
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr     \
            --sysconfdir=/etc \
            --disable-static  \
            --disable-gssapi
make -j"$JOBS"
# This package has no tests

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Compile and run a small program that uses the library
cat > "$STAGE/t.c" <<'EOF'
#include <stdio.h>
#include <rpc/rpc.h>
int main(void) { printf("%s\n", clnt_sperrno(RPC_TIMEDOUT)); return 0; }
EOF
gcc -I"$STAGE/usr/include/tirpc" "$STAGE/t.c" -L"$STAGE/usr/lib" -ltirpc -o "$STAGE/t"
[ "$(LD_LIBRARY_PATH=$STAGE/usr/lib "$STAGE/t")" = "RPC: Timed out" ] || stop "the test program failed"

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  popd
EOT
