#!/bin/bash
# rsync 3.5.3
# https://www.linuxfromscratch.org/blfs/view/systemd/basicnet/rsync.html
# Only the program: the rsync server is not set up.
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "rsync: stopped at line $LINENO: do not install"' ERR
stop() { echo "rsync: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=rsync-3.5.3
TARBALL=$PKG.tar.gz
URL=https://www.samba.org/ftp/rsync/src/$TARBALL
SHA256=5e7bf581746e89bceb8f07ee0737e8e507ce8502a939354a24da1411c4dc8446
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/rsync}
JOBS=$(nproc)

pkgconf --exists popt || stop "install popt first"
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
# An interrupted test run can leave read-only folders behind
[ ! -d "$PKG" ] || chmod -R u+w "$PKG" 2> /dev/null || true
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr    \
            --disable-xxhash \
            --without-included-zlib
make -j"$JOBS"
make check 2>&1 | tee "$KEEP/make-check.log"
grep -qE '^ +[1-9][0-9]* passed' "$KEEP/make-check.log"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Copy a folder, change it, and copy again
R=$STAGE/usr/bin/rsync
"$R" --version | sed -n 1p
cp -r support "$STAGE/a"
"$R" -a "$STAGE/a/" "$STAGE/b/"
diff -r "$STAGE/a" "$STAGE/b"
echo new > "$STAGE/a/new-file"
rm "$STAGE/a/Makefile" 2> /dev/null || rm "$STAGE/a/rsyncstats"
"$R" -a --delete "$STAGE/a/" "$STAGE/b/"
diff -r "$STAGE/a" "$STAGE/b"

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  popd
EOT
