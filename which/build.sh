#!/bin/bash
# which 2.26
# https://www.linuxfromscratch.org/blfs/view/systemd/general/which.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "which: stopped at line $LINENO: do not install"' ERR
stop() { echo "which: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=which-2.26
TARBALL=$PKG.tar.gz
URL=https://ftpmirror.gnu.org/which/$TARBALL
SHA256=758dc7d6fb44b9a2812a2884cacc6d19227dd3258d165357381a752cfa94f4b2
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/which}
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

./configure --prefix=/usr
make -j"$JOBS"
# This package has no tests

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"
[ "$("$STAGE/usr/bin/which" bash)" = "$(type -P bash)" ] || stop "did not find bash"
if "$STAGE/usr/bin/which" no-such-program 2> /dev/null; then stop "found a program that does not exist"; fi

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  popd
EOT
