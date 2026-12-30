#!/bin/bash
# popt 1.19, used by rsync
# https://www.linuxfromscratch.org/blfs/view/systemd/general/popt.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "popt: stopped at line $LINENO: do not install"' ERR
stop() { echo "popt: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=popt-1.19
TARBALL=$PKG.tar.gz
URL=https://ftp.osuosl.org/pub/rpm/popt/releases/popt-1.x/$TARBALL
SHA256=c25a4838fc8e4c1c8aacb8bd620edb3084a3d63bf8987fdad3ca2758c63240f9
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/popt}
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

./configure --prefix=/usr --disable-static
make -j"$JOBS"
make check 2>&1 | tee "$KEEP/make-check.log"
grep -qE '^# PASS: +[1-9]' "$KEEP/make-check.log"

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
  popd
EOT
