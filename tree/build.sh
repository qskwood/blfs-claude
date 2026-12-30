#!/bin/bash
# tree 2.3.2
# https://www.linuxfromscratch.org/blfs/view/systemd/general/tree.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "tree: stopped at line $LINENO: do not install"' ERR
stop() { echo "tree: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=unix-tree-2.3.2
TARBALL=$PKG.tar.bz2
URL=https://gitlab.com/OldManProgrammer/unix-tree/-/archive/2.3.2/$TARBALL
SHA256=7e6bd141e89b6d951da8ce1757d16b832fb52ef69a7259a23669981f22a49cbb
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/tree}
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

make -j"$JOBS"
# This package has no tests

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make PREFIX="$STAGE/usr" MANDIR="$STAGE/usr/share/man" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"
mkdir -p "$STAGE/t/x/y"
touch "$STAGE/t/x/y/z"
OUT=$("$STAGE/usr/bin/tree" "$STAGE/t")
grep -qE '[23] directories, 1 file' <<< "$OUT" || stop "wrong output"

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make PREFIX=/usr MANDIR=/usr/share/man install
  popd
EOT
