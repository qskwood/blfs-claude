#!/bin/bash
# openssl 4.0.4, security update for LFS 13.1-systemd (which shipped 4.0.1)
# Fixes: sa-13.1-021, sa-13.1-046 (high), sa-13.1-172. Stays in the 4.0 series,
# which is supported until 2027-05-14; the LFS development book uses 4.1.
# https://www.linuxfromscratch.org/lfs/view/13.1-systemd/chapter08/openssl.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=openssl-4.0.4
TARBALL=$PKG.tar.gz
URL=https://github.com/openssl/openssl/releases/download/$PKG/$TARBALL
SHA256=88224ea8adb1e1802465e2c9095decc7ab8b44b55b9bcf734745bfc2acfa4cd2
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/openssl

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./config --prefix=/usr         \
         --openssldir=/etc/ssl \
         --libdir=lib          \
         shared                \
         zlib-dynamic
make -j"$(nproc)"
# OpenSSL's tests have their own use for a variable called TOP, so hide this one
env -u TOP make test 2>&1 | tee "$KEEP/test.log" || true
grep -qE '^Files=[0-9]{3,}, Tests=[1-9][0-9]*' "$KEEP/test.log" || { echo "The tests did not finish"; exit 1; }
# The book: 30-test_afalg.t fails when the kernel lacks some crypto options
BAD=$(grep -oE '^[0-9]+-test_[A-Za-z0-9_]+\.t +\(Wstat' "$KEEP/test.log" | awk '{print $1}' | sort -u |
      grep -vx '30-test_afalg.t' || true)
[ -z "$BAD" ] || { echo "TESTS FAILED:" $BAD; exit 1; }
grep -qx 'Result: PASS' "$KEEP/test.log" || grep -q '^30-test_afalg.t .*Wstat' "$KEEP/test.log" ||
  { echo "The tests failed, see $KEEP/test.log"; exit 1; }

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
SSHD_PID=
trap '[ -z "$SSHD_PID" ] || kill $SSHD_PID; rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" INSTALL_LIBS= MANSUFFIX=ssl install > /dev/null
mv "$STAGE/usr/share/doc/openssl" "$STAGE/usr/share/doc/$PKG"
cp -fr doc/* "$STAGE/usr/share/doc/$PKG"
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# This replaces libraries in use, so check that existing programs can use them:
# same library names, and every function the current ones provide is still there
soname() { readelf -d "$1" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'; }
funcs()  { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
for l in libcrypto.so.4 libssl.so.4; do
  OLD=/usr/lib/$l NEW=$STAGE/usr/lib/$l
  [ "$(soname $OLD)" = "$(soname "$NEW")" ] || { echo "$l: name changed, do not install"; exit 1; }
  [ "$(funcs "$NEW" | wc -l)" -gt 100 ]
  GONE=$(comm -23 <(funcs $OLD) <(funcs "$NEW"))
  [ -z "$GONE" ] || { echo "$l: functions removed, do not install:" $GONE; exit 1; }
done

# Try the installed programs with the new libraries
export LD_LIBRARY_PATH=$STAGE/usr/lib OPENSSL_MODULES=$STAGE/usr/lib/ossl-modules
[ "$(openssl version | grep -o 'Library: OpenSSL [0-9.]*')" = "Library: OpenSSL 4.0.4" ]
[ "$(printf abc | sha256sum | cut -c1-16)" = ba7816bf8f01cfea ]
/usr/bin/kmod --version > /dev/null
printf 'root ALL=(ALL) ALL\n' > "$STAGE/sudoers"; chmod 440 "$STAGE/sudoers"
/usr/sbin/visudo -cf "$STAGE/sudoers" > /dev/null         # uses sudo's libraries
wget -q -O /dev/null https://www.linuxfromscratch.org/
python3 -c 'import ssl, urllib.request as u
assert ssl.OPENSSL_VERSION.startswith("OpenSSL 4.0.4"), ssl.OPENSSL_VERSION
assert u.urlopen("https://www.linuxfromscratch.org/", timeout=20).status == 200'
echo "Checked: openssl, sha256sum, kmod, visudo, wget, python"

# Start a private SSH server with the new libraries, and log in to it
S=$STAGE/ssh PORT=22022
mkdir "$S"
ssh-keygen -q -t ed25519 -N '' -f "$S/host"
ssh-keygen -q -t rsa -b 3072 -N '' -f "$S/user"            # RSA, like your own key
/usr/sbin/sshd -D -e -f /dev/null -p $PORT -h "$S/host" -o ListenAddress=127.0.0.1 \
  -o AuthorizedKeysFile="$S/user.pub" -o StrictModes=no -o PidFile=none 2> "$S/log" &
SSHD_PID=$!
sleep 1
grep -q "$STAGE/usr/lib/libcrypto" /proc/$SSHD_PID/maps
[ "$(ssh -F /dev/null -i "$S/user" -p $PORT -o BatchMode=yes -o StrictHostKeyChecking=no \
     -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "$(id -un)@127.0.0.1" echo ssh-works)" = ssh-works ] ||
  { cat "$S/log"; echo "SSH does not work with this version: do not install"; exit 1; }
unset LD_LIBRARY_PATH OPENSSL_MODULES
echo "Checked: SSH server and client"
echo "Compatibility checks passed"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo make INSTALL_LIBS= MANSUFFIX=ssl install
  sudo mv -v /usr/share/doc/openssl /usr/share/doc/$PKG
  sudo cp -fr doc/* /usr/share/doc/$PKG
  popd
Keep this SSH session open, and check that a NEW one works before you reboot.
EOF
