#!/bin/bash
# shadow-4.20.4, security update for LFS 13.1-systemd
# Fixes: sa-13.1-143 (medium)
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/shadow.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
trap 'echo "shadow: stopped at line $LINENO: do not install"' ERR
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=shadow-4.20.4
TARBALL=$PKG.tar.xz
URL=https://github.com/shadow-maint/shadow/releases/download/4.20.4/shadow-4.20.4.tar.xz
SHA256=639d03cd7821b4086deba50485a1b8041acbb0d1d3c33c20ebd4708e0eeb9bc7
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/shadow

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

find man -name Makefile.in -exec sed -i 's/getspnam\.3 / /' {} \;
find man -name Makefile.in -exec sed -i 's/passwd\.5 / /'   {} \;
sed -e 's:#ENCRYPT_METHOD SHA512:ENCRYPT_METHOD YESCRYPT:' \
    -e 's:/var/spool/mail:/var/mail:'                      \
    -e '/PATH=/{s@/sbin:@@;s@/bin:@@}'                     \
    -i etc/login.defs
./configure --sysconfdir=/etc   \
            --disable-static    \
            --with-{b,yes}crypt \
            --without-libbsd    \
            --disable-logind    \
            --with-group-name-max-length=32
make -j"$(nproc)"
# This package has no tests that can run here; see the checks below instead

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
SSHD_PID=
trap '[ -z "$SSHD_PID" ] || kill $SSHD_PID; rm -rf "$STAGE"' EXIT
make exec_prefix=/usr DESTDIR="$STAGE" install > /dev/null
make -C man DESTDIR="$STAGE" install-man > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Existing programs use this library, so check that nothing they need is gone
soname() { readelf -d "$1" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'; }
funcs()  { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
OLD=/usr/lib/libsubid.so.6 NEW=$STAGE/usr/lib/libsubid.so.6
[ "$(soname $OLD)" = "$(soname "$NEW")" ]
[ "$(funcs "$NEW" | wc -l)" -gt 5 ]
GONE=$(comm -23 <(funcs $OLD) <(funcs "$NEW"))
[ -z "$GONE" ] || { echo "Functions removed, do not install:" $GONE; exit 1; }
export LD_LIBRARY_PATH=$STAGE/usr/lib
# The same programs, with the same special permissions, as now
for f in chage chfn chsh gpasswd newgidmap newgrp newuidmap passwd su login; do
  [ "$(stat -c %a /usr/bin/$f)" = "$(stat -c %a "$STAGE/usr/bin/$f")" ] ||
    { echo "$f: different permissions, do not install"; exit 1; }
  ! ldd "$STAGE/usr/bin/$f" | grep 'not found'
done
# Create a user and set a password in a private copy of the account files
P=$STAGE/root
mkdir -p "$P/etc"
printf 'root:x:0:0::/root:/bin/bash\n' > "$P/etc/passwd"
printf 'root:x:0:\n' > "$P/etc/group"
printf 'root:!:20000:0:99999:7:::\n' > "$P/etc/shadow"
printf 'root:!::\n' > "$P/etc/gshadow"
cp "$STAGE/etc/login.defs" "$P/etc/"
"$STAGE/usr/sbin/useradd" -P "$P" -M -u 1234 tester
echo 'tester:Test-pass-1' | "$STAGE/usr/sbin/chpasswd" -P "$P"
grep -q '^tester:x:1234:' "$P/etc/passwd"
HASH=$(awk -F: '$1 == "tester" {print $2}' "$P/etc/shadow")
python3 - "$HASH" <<'PY'
import sys
from ctypes import CDLL, c_char_p
crypt = CDLL("libcrypt.so.2").crypt
crypt.restype, crypt.argtypes = c_char_p, (c_char_p, c_char_p)
h = sys.argv[1].encode()
assert h.startswith(b"$y$"), h                  # yescrypt, like your passwords now
assert crypt(b"Test-pass-1", h) == h and crypt(b"wrong", h) != h
PY
echo "New default settings compared with yours in /etc/login.defs (yours are kept):"
diff <(grep -vE '^#|^$' /etc/login.defs) <(grep -vE '^#|^$' "$STAGE/etc/login.defs") && echo "  no differences"
unset LD_LIBRARY_PATH
echo "Compatibility checks passed: program permissions, adding a user and setting a password"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo tar -C /etc -cpf /etc/shadow-settings.tar login.defs limits login.access default/useradd
  sudo make exec_prefix=/usr install
  sudo make -C man install-man
  sudo tar -C /etc -xpf /etc/shadow-settings.tar      # put your settings back
  sudo rm -v /etc/shadow-settings.tar
  popd
EOF
