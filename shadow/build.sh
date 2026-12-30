#!/bin/bash
# shadow 4.20.5 with PAM
# https://www.linuxfromscratch.org/blfs/view/systemd/postlfs/shadow.html
# 4.20.5 also fixes CVE-2026-150246; the book still has 4.20.4.
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "shadow: stopped at line $LINENO: do not install"' ERR
stop() { echo "shadow: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=shadow-4.20.5
TARBALL=$PKG.tar.xz
URL=https://github.com/shadow-maint/shadow/releases/download/4.20.5/$TARBALL
SHA256=31bd734264278d49e6098282274a20f6bc2fe7224ccecd722a4d21cc45dc980b
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/shadow}

pkgconf --exists pam || stop "install Linux-PAM first"
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget -O "$TARBALL" "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

find man -name Makefile.in -exec sed -i 's/getspnam\.3 / /' {} \;
find man -name Makefile.in -exec sed -i 's/passwd\.5 / /'   {} \;
sed -e 's@#ENCRYPT_METHOD DES@ENCRYPT_METHOD YESCRYPT@' \
    -e 's@/var/spool/mail@/var/mail@'                   \
    -e '/PATH=/{s@/sbin:@@;s@/bin:@@}'                  \
    -i etc/login.defs
./configure --sysconfdir=/etc   \
            --disable-static    \
            --without-libbsd    \
            --with-libpam       \
            --with-{b,yes}crypt \
            --with-group-name-max-length=32
make -j"$(nproc)"
# This package has no tests that can run here; keep/linux-pam/test-logins.sh
# tries it out instead

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make exec_prefix=/usr pamddir= DESTDIR="$STAGE" install > /dev/null
make -C man DESTDIR="$STAGE" install-man > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Existing programs use this library, so check that nothing they need is gone
soname() { readelf -d "$1" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'; }
funcs()  { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
OLD=/usr/lib/libsubid.so.6 NEW=$STAGE/usr/lib/libsubid.so.6
[ "$(soname $OLD)" = "$(soname "$NEW")" ]
[ "$(funcs "$NEW" | wc -l)" -gt 5 ]
GONE=$(comm -23 <(funcs $OLD) <(funcs "$NEW"))
[ -z "$GONE" ] || stop "functions removed: $GONE"
export LD_LIBRARY_PATH=$STAGE/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
# The same programs, with the same special permissions, as now
for f in chage chfn chsh gpasswd newgidmap newgrp newuidmap passwd su login; do
  [ "$(stat -c %a /usr/bin/$f)" = "$(stat -c %a "$STAGE/usr/bin/$f")" ] ||
    stop "$f has different permissions"
  if ldd "$STAGE/usr/bin/$f" | grep 'not found'; then stop "$f needs a missing library"; fi
done
ldd "$STAGE/usr/bin/login" | grep libpam > /dev/null || stop "built without PAM"
unset LD_LIBRARY_PATH

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install, with a root shell open in another window:"
cat <<EOT
  pushd $TOP/$PKG
  sudo bash /sources/blfs/keep/linux-pam/install-config.sh
  sudo cp -pv /etc/login.defs /etc/login.defs.mine
  sudo make exec_prefix=/usr pamddir= install
  sudo make -C man install-man
  sudo mv -v /etc/login.defs.mine /etc/login.defs      # put your settings back
  popd
EOT
