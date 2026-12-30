#!/bin/bash
# pkgconf-3.0.11, security update for LFS 13.1-systemd
# Fixes: sa-13.1-142 (low)
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/pkgconf.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
trap 'echo "pkgconf: stopped at line $LINENO: do not install"' ERR
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=pkgconf-3.0.11
TARBALL=$PKG.tar.xz
URL=https://distfiles.ariadne.space/pkgconf/pkgconf-3.0.11.tar.xz
SHA256=d0cd841bc8e55b9da888106c00dc256d05b7d1d8e5a46f4be4eb4c5125bd2dc4
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/pkgconf

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

# The book removes a test that stops the build, and unpacks Meson because it comes
# later in the book; here the installed Meson is used
sed '/^test_api_util_exe/,/^test(.*test_api_util_exe)/d' -i meson.build
mkdir build
cd build
meson setup --prefix=/usr --buildtype=release ..
ninja
ninja test 2>&1 | tee "$KEEP/test.log"
grep -qE '^Fail: +0' "$KEEP/test.log"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
SSHD_PID=
trap '[ -z "$SSHD_PID" ] || kill $SSHD_PID; rm -rf "$STAGE"' EXIT
DESTDIR="$STAGE" ninja install > /dev/null
mv "$STAGE/usr/share/doc/pkgconf" "$STAGE/usr/share/doc/$PKG"
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

export LD_LIBRARY_PATH=$STAGE/usr/lib
# The answers must be the same as now for every library, except pkgconf itself
ALL() { "$1" --list-all | awk '{print $1}' | grep -vxE 'pkg-config|(lib)?pkgconf' | sort; }
[ "$(ALL /usr/bin/pkgconf | wc -l)" -gt 20 ]
diff <(LD_LIBRARY_PATH= ALL /usr/bin/pkgconf) <(ALL "$STAGE/usr/bin/pkgconf")
for m in $(LD_LIBRARY_PATH= ALL /usr/bin/pkgconf); do
  for o in --modversion "--cflags --libs" "--static --libs"; do
    [ "$(LD_LIBRARY_PATH= /usr/bin/pkgconf $o $m 2>&1)" = "$("$STAGE/usr/bin/pkgconf" $o $m 2>&1)" ] ||
      { echo "Different answer for: $o $m"; exit 1; }
  done
done
unset LD_LIBRARY_PATH
echo "Compatibility checks passed: same answers as the current version for every library"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo ninja -C build install
  sudo mv -v /usr/share/doc/pkgconf{,-3.0.11}
  popd
EOF
