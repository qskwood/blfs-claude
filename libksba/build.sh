#!/bin/bash
# libksba 1.9.3, needed by GnuPG
# https://www.linuxfromscratch.org/blfs/view/systemd/general/libksba.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "libksba: stopped at line $LINENO: do not install"' ERR
stop() { echo "libksba: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libksba-1.9.3
TARBALL=$PKG.tar.bz2
URL=https://www.gnupg.org/ftp/gcrypt/libksba/$TARBALL
SHA256=56738cd7b2cf8f614dd3e6da5d54108b94c554d902054426ed479b92986c7217
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/libksba}
JOBS=$(nproc)

pkgconf --exists gpg-error || stop "install libgpg-error first"
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr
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
  popd
EOT
