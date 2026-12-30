#!/bin/bash
# libgcrypt 1.12.5, needed by GnuPG
# https://www.linuxfromscratch.org/blfs/view/systemd/general/libgcrypt.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "libgcrypt: stopped at line $LINENO: do not install"' ERR
stop() { echo "libgcrypt: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libgcrypt-1.12.5
TARBALL=$PKG.tar.bz2
URL=https://www.gnupg.org/ftp/gcrypt/libgcrypt/$TARBALL
SHA256=e44f3071bd66b6b06b7982af42bef28001984f7ea240f9fa74b575202686cbdd
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/libgcrypt}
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
