#!/bin/bash
# libuv 1.53.0, needed by CMake
# https://www.linuxfromscratch.org/blfs/view/systemd/general/libuv.html
# early-return.patch is libuv's own fix, made after 1.53.0: timed waits could end
# slightly early on Linux, which made the test closed_fd_events fail now and then.
# https://github.com/libuv/libuv/pull/5444
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "libuv: stopped at line $LINENO: do not install"' ERR
stop() { echo "libuv: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=libuv-v1.53.0
TARBALL=$PKG.tar.gz
URL=https://dist.libuv.org/dist/v1.53.0/$TARBALL
SHA256=cb0d6dd2128d5a95bd242c6cc982a24fe608fa93da57b6b4ec763b0018c53e64
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/libuv}
JOBS=$(nproc)

HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
[ ! -d "$PKG" ] || chmod -R u+w "$PKG" 2> /dev/null || true
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

patch -Np1 -i "$HERE/early-return.patch"
sh autogen.sh
./configure --prefix=/usr --disable-static
make -j"$JOBS"
make check 2>&1 | tee "$KEEP/make-check.log"
[ "$(grep -cE '^ok [0-9]+ - ' "$KEEP/make-check.log")" -gt 400 ] || stop "not all tests ran"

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
