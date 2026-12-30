#!/bin/bash
# libgpg-error 1.62, needed by GnuPG
# https://www.linuxfromscratch.org/blfs/view/systemd/general/libgpg-error.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "libgpg-error: stopped at line $LINENO: do not install"' ERR
stop() { echo "libgpg-error: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libgpg-error-1.62
TARBALL=$PKG.tar.bz2
URL=https://www.gnupg.org/ftp/gcrypt/libgpg-error/$TARBALL
SHA256=d83366a8b18ed79fcd8225bf5711bf7091edde40728b6a490b8ad0a7c012efd7
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/libgpg-error}
JOBS=$(nproc)

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr --sysconfdir=/etc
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
