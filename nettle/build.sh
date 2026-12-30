#!/bin/bash
# nettle 4.0, needed by GnuTLS
# https://www.linuxfromscratch.org/blfs/view/systemd/postlfs/nettle.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "nettle: stopped at line $LINENO: do not install"' ERR
stop() { echo "nettle: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=nettle-4.0
TARBALL=$PKG.tar.gz
URL=https://ftpmirror.gnu.org/nettle/$TARBALL
SHA256=3addbc00da01846b232fb3bc453538ea5468da43033f21bb345cb1e9073f5094
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/nettle}
JOBS=$(nproc)

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr --disable-static
make -j"$JOBS"
make check 2>&1 | tee "$KEEP/make-check.log"
grep -E '^(# PASS: +|All )[1-9]' "$KEEP/make-check.log" > /dev/null || stop "the tests did not run"
if grep -E '^# (FAIL|ERROR|XPASS): +[1-9]' "$KEEP/make-check.log"; then stop "tests failed"; fi

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  sudo chmod -v 755 /usr/lib/lib{hogweed,nettle}.so
  sudo install -v -m755 -d /usr/share/doc/nettle-4.0
  sudo install -v -m644 nettle.{html,pdf} /usr/share/doc/nettle-4.0
  popd
EOT
