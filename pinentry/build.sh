#!/bin/bash
# pinentry 1.3.3, asks for passphrases for GnuPG
# https://www.linuxfromscratch.org/blfs/view/systemd/general/pinentry.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "pinentry: stopped at line $LINENO: do not install"' ERR
stop() { echo "pinentry: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=pinentry-1.3.3
TARBALL=$PKG.tar.bz2
URL=https://www.gnupg.org/ftp/gcrypt/pinentry/$TARBALL
SHA256=c2970f16d6afb66ecddfca767d743936c86239bff936eed7fd7597a678414b63
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/pinentry}
JOBS=$(nproc)

pkgconf --exists gpg-error || stop "install libgpg-error first"
pkgconf --exists libassuan || stop "install libassuan first"
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr --enable-pinentry-tty
make -j"$JOBS"
# This package has no tests

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"
for p in curses tty; do
  OUT=$(printf 'GETINFO flavor\nBYE\n' | "$STAGE/usr/bin/pinentry-$p")
  grep "^D .*$p" <<< "$OUT" > /dev/null || stop "pinentry-$p does not work"
done

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  popd
EOT
