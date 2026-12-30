#!/bin/bash
# patch-2.8.1, security update for LFS 13.1-systemd
# Fixes: sa-13.1-087 (medium)
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/patch.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
trap 'echo "patch: stopped at line $LINENO: do not install"' ERR
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=patch-2.8.1
TARBALL=$PKG.tar.xz
URL=https://ftpmirror.gnu.org/patch/patch-2.8.1.tar.xz
SHA256=3240c7959c5347c8ed347e3c4201c0337bf4240d5cf09d68889e58eeaba30e17
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/patch

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr
make -j"$(nproc)"
make check 2>&1 | tee "$KEEP/test.log"
grep -qE '^# FAIL: +0' "$KEEP/test.log"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
SSHD_PID=
trap '[ -z "$SSHD_PID" ] || kill $SSHD_PID; rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

mkdir "$STAGE/t"
printf 'one\ntwo\n' > "$STAGE/t/a"
printf 'one\n2\n' > "$STAGE/t/b"
(cd "$STAGE/t" && diff -u a b > p || true
 "$STAGE/usr/bin/patch" -s a p && cmp a b)
echo "Compatibility checks passed: applying a patch"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  popd
EOF
