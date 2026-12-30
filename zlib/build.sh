#!/bin/bash
# zlib-1.4, security update for LFS 13.1-systemd
# Fixes: sa-13.1-104 (medium)
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/zlib.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
trap 'echo "zlib: stopped at line $LINENO: do not install"' ERR
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=zlib-1.4
TARBALL=$PKG.tar.gz
URL=https://zlib.net/fossils/zlib-1.4.tar.gz
SHA256=02dd159783677a749c04adbdd02b55b8a2bcc7e054f51b76b549199a916ad584
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/zlib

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
grep -q 'zlib shared test OK' "$KEEP/test.log"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
SSHD_PID=
trap '[ -z "$SSHD_PID" ] || kill $SSHD_PID; rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
rm -f "$STAGE/usr/lib/libz.a"
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Existing programs use this library, so check that nothing they need is gone
soname() { readelf -d "$1" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'; }
funcs()  { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
OLD=/usr/lib/libz.so.1 NEW=$STAGE/usr/lib/libz.so.1
[ "$(soname $OLD)" = "$(soname "$NEW")" ]
[ "$(funcs "$NEW" | wc -l)" -gt 5 ]
GONE=$(comm -23 <(funcs $OLD) <(funcs "$NEW"))
[ -z "$GONE" ] || { echo "Functions removed, do not install:" $GONE; exit 1; }
export LD_LIBRARY_PATH=$STAGE/usr/lib
[ "$(python3 -c 'import zlib; print(zlib.ZLIB_RUNTIME_VERSION)')" = 1.4 ]
python3 -c 'import os, zlib, gzip
d = os.urandom(300000) + b"abc" * 300000
for level in range(10): assert zlib.decompress(zlib.compress(d, level)) == d
assert gzip.decompress(gzip.compress(d)) == d'
python3 -c 'import gzip, sys; sys.stdout.buffer.write(gzip.compress(b"hello"))' | gzip -dc | grep -qx hello
kmod --version > /dev/null
readelf -S /usr/bin/ssh > /dev/null
# SSH uses zlib, so log in to a private SSH server, with compression
S=$STAGE/ssh PORT=22023
mkdir "$S"
ssh-keygen -q -t ed25519 -N '' -f "$S/host"
ssh-keygen -q -t ed25519 -N '' -f "$S/user"
/usr/sbin/sshd -D -e -f /dev/null -p $PORT -h "$S/host" -o ListenAddress=127.0.0.1 -o Compression=yes \
  -o AuthorizedKeysFile="$S/user.pub" -o StrictModes=no -o PidFile=none 2> "$S/log" &
SSHD_PID=$!
sleep 1
[ "$(ssh -C -F /dev/null -i "$S/user" -p $PORT -o BatchMode=yes -o StrictHostKeyChecking=no \
     -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "$(id -un)@127.0.0.1" echo ssh-works)" = ssh-works ] ||
  { cat "$S/log"; echo "SSH does not work with this version: do not install"; exit 1; }
unset LD_LIBRARY_PATH
echo "Compatibility checks passed: SSH, Python, gzip data and kmod"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  sudo rm -fv /usr/lib/libz.a
  popd
EOF
