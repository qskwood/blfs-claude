#!/bin/bash
# libarchive 3.8.12, needed by CMake
# https://www.linuxfromscratch.org/blfs/view/systemd/general/libarchive.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "libarchive: stopped at line $LINENO: do not install"' ERR
stop() { echo "libarchive: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libarchive-3.8.12
TARBALL=$PKG.tar.xz
URL=https://github.com/libarchive/libarchive/releases/download/v3.8.12/$TARBALL
SHA256=eee4c0cd98fd69ca77fa1d8aaca8fc5ecbb93551f3f577ab4fa81cee86faa950
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/libarchive}
JOBS=$(nproc)

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
[ ! -d "$PKG" ] || chmod -R u+w "$PKG" 2> /dev/null || true
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr --disable-static
make -j"$JOBS"
make -j"$JOBS" check 2>&1 | tee "$KEEP/make-check.log"
grep -qE '^# PASS: +[1-9]' "$KEEP/make-check.log"
if grep -E '^# (FAIL|ERROR): +[1-9]' "$KEEP/make-check.log"; then stop "tests failed"; fi

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
ln -s bsdunzip "$STAGE/usr/bin/unzip"
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Pack and unpack a folder in several formats with the new programs
export LD_LIBRARY_PATH=$STAGE/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
B=$STAGE/usr/bin
for f in tar.gz tar.xz tar.zst tar.bz2 zip 7z; do
  "$B/bsdtar" -acf "$STAGE/t.$f" doc
  mkdir "$STAGE/out"
  if [ $f = zip ]; then "$B/unzip" -q "$STAGE/t.$f" -d "$STAGE/out"; else "$B/bsdtar" -xf "$STAGE/t.$f" -C "$STAGE/out"; fi
  diff -r doc "$STAGE/out/doc" || stop "$f went wrong"
  rm -rf "$STAGE/out"
done
unset LD_LIBRARY_PATH

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  sudo ln -sfv bsdunzip /usr/bin/unzip
  popd
EOT
