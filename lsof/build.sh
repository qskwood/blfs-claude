#!/bin/bash
# lsof 4.99.7
# https://www.linuxfromscratch.org/blfs/view/systemd/general/lsof.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "lsof: stopped at line $LINENO: do not install"' ERR
stop() { echo "lsof: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=lsof-4.99.7
TARBALL=$PKG.tar.gz
URL=https://github.com/lsof-org/lsof/releases/download/4.99.7/$TARBALL
SHA256=4a10391aab0b8ce1f539e82a1966693b2a6cf225972a6504ebb7ec4fa71675de
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/lsof}
JOBS=$(nproc)

pkgconf --exists libtirpc || stop "install libtirpc first"
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
# An interrupted test run can leave read-only folders behind
[ ! -d "$PKG" ] || chmod -R u+w "$PKG" 2> /dev/null || true
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr --disable-static
make -j"$JOBS"
# The full tests need root, nmap and a kernel option (POSIX_MQUEUE), so the
# main uses of lsof are checked below instead

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

L=$STAGE/usr/bin/lsof
export LD_LIBRARY_PATH=$STAGE/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
# Output goes through a file, because grep -q would close the pipe early
"$L" -v > "$STAGE/v" 2>&1
grep -q 'revision: 4.99.7' "$STAGE/v" || stop "wrong version"
exec 7> "$STAGE/open-file"
"$L" -a -p $$ -d 7 > "$STAGE/o1" 2> /dev/null || true
exec 7>&-
grep -q open-file "$STAGE/o1" || stop "did not find an open file"
"$L" -p $$ > "$STAGE/o2" 2> /dev/null || true
grep -q /usr/lib/libc.so.6 "$STAGE/o2" || stop "did not find a library in use"
python3 -c 'import socket,time; s=socket.socket(); s.bind(("127.0.0.1",44331)); s.listen(); time.sleep(20)' &
SRV=$!
sleep 1
"$L" -nP -iTCP:44331 -sTCP:LISTEN > "$STAGE/o3" 2> /dev/null || true
kill $SRV
grep -q "$SRV.*127.0.0.1:44331" "$STAGE/o3" || stop "did not find an open port"
unset LD_LIBRARY_PATH

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  popd
EOT
