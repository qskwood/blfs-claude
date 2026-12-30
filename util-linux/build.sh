#!/bin/bash
# util-linux 2.42.4, security update for LFS 13.1-systemd (which shipped 2.42.2)
# Fixes: sa-13.1-048 (high)
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/util-linux.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=util-linux-2.42.4
TARBALL=$PKG.tar.xz
URL=https://www.kernel.org/pub/linux/utils/util-linux/v2.42/$TARBALL
SHA256=fbd62a100ab7bb8746ba0661255c3c48185b1e9021507c624da01fbc696330ec
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/util-linux

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --bindir=/usr/bin     \
            --libdir=/usr/lib     \
            --runstatedir=/run    \
            --sbindir=/usr/sbin   \
            --disable-chfn-chsh   \
            --disable-login       \
            --disable-nologin     \
            --disable-su          \
            --disable-setpriv     \
            --disable-runuser     \
            --disable-pylibmount  \
            --disable-liblastlog2 \
            --disable-static      \
            --without-python      \
            ADJTIME_PATH=/var/lib/hwclock/adjtime \
            --docdir=/usr/share/doc/$PKG
make -j"$(nproc)"

# Never run these tests as root: the book warns they can harm the system
make -k check 2>&1 | tee "$KEEP/make-check.log" || true
grep -qE '^ *(All [0-9]+ tests PASSED|[0-9]+ tests of [0-9]+ FAILED)' "$KEEP/make-check.log" ||
  { echo "The tests did not finish"; exit 1; }
# Allow two failures that only reflect options left out of the kernel:
# - lsfd/mkfds-inotify needs CONFIG_NETLINK_DIAG (noted in the book)
# - lsfd/column-source expects CONFIG_USER_NS
OK_FAIL=lsfd/mkfds-inotify
[ -e /proc/self/ns/user ] || OK_FAIL="$OK_FAIL|lsfd/column-source"
BAD=$(sed -n '/tests of [0-9]* FAILED/,$p' "$KEEP/make-check.log" |
      grep -oE '^ +[a-z][a-z0-9_.-]*/[A-Za-z0-9_.-]+$' | tr -d ' ' | grep -vxE "$OK_FAIL" || true)
[ -z "$BAD" ] || { echo "TESTS FAILED:" $BAD; exit 1; }

# Trial install into a temporary folder, for the file list and the checks below.
# Only root can change file owners, so skip that part here.
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir "$STAGE/skip"
ln -s /usr/bin/true "$STAGE/skip/chown"
ln -s /usr/bin/true "$STAGE/skip/chgrp"
PATH=$STAGE/skip:$PATH make DESTDIR="$STAGE" install > /dev/null
rm -r "$STAGE/skip"
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# This replaces libraries in use, so check that existing programs can use them:
# same library names, and every function the current ones provide is still there
soname() { readelf -d "$1" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'; }
funcs()  { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
for l in libblkid libfdisk libmount libsmartcols libuuid; do
  OLD=/usr/lib/$l.so.1 NEW=$STAGE/usr/lib/$l.so.1
  [ "$(soname $OLD)" = "$(soname "$NEW")" ] || { echo "$l: name changed, do not install"; exit 1; }
  [ -n "$(funcs "$NEW")" ]
  GONE=$(comm -23 <(funcs $OLD) <(funcs "$NEW"))
  [ -z "$GONE" ] || { echo "$l: functions removed, do not install:" $GONE; exit 1; }
done
# Try the new programs, and existing ones with the new libraries
export LD_LIBRARY_PATH=$STAGE/usr/lib
[ "$("$STAGE/usr/bin/findmnt" -no FSTYPE /)" = "$(LD_LIBRARY_PATH= findmnt -no FSTYPE /)" ]
"$STAGE/usr/bin/findmnt" --verify > /dev/null
"$STAGE/usr/bin/mount" --version | grep -q 2.42.4
"$STAGE/usr/sbin/agetty" --version | grep -q 2.42.4
HELP=$(/usr/sbin/tune2fs 2>&1 || true)     # with no arguments it only prints its help
grep -q '^Usage' <<< "$HELP"
systemctl --version > /dev/null
unset LD_LIBRARY_PATH
echo "Compatibility checks passed"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  popd
Then check it, and reboot:
  ls -l /usr/bin/{mount,umount}   # both should show -rwsr-xr-x root root
  findmnt --verify
EOF
