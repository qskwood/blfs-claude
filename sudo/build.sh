#!/bin/bash
# sudo 1.9.17p2 with PAM
# https://www.linuxfromscratch.org/blfs/view/systemd/postlfs/sudo.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "sudo: stopped at line $LINENO: do not install"' ERR
stop() { echo "sudo: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=sudo-1.9.17p2
TARBALL=$PKG.tar.gz
URL=https://www.sudo.ws/dist/$TARBALL
SHA256=4a38a1ab3adb1199257edc2a7c4a2bd714665eb605b04368843b06dada2cfcfb
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/sudo}

pkgconf --exists pam || stop "install Linux-PAM first"
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget -O "$TARBALL" "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

# Book's fix for building with OpenSSL 4
sed -e 's/\([->.a-zA-Z_]*\)->length/ASN1_STRING_length(\1)/' \
    -i lib/iolog/hostcheck.c

./configure --prefix=/usr         \
            --libexecdir=/usr/lib \
            --with-secure-path    \
            --with-env-editor     \
            --with-pam            \
            --docdir=/usr/share/doc/$PKG \
            --with-passprompt="[sudo] password for %p: "
make -j"$(nproc)"
env LC_ALL=C make check 2>&1 | tee "$KEEP/make-check.log"
if grep -i failed "$KEEP/make-check.log"; then stop "tests failed"; fi
[ "$(grep -c '100% success rate' "$KEEP/make-check.log")" -gt 10 ] || stop "not all tests ran"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'chmod -R u+w "$STAGE"; rm -rf "$STAGE"' EXIT
unshare --user --map-root-user --map-auto make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"
ldd "$STAGE/usr/lib/sudo/sudoers.so" | grep libpam > /dev/null || stop "built without PAM"

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install, with a root shell open in another window (/etc/sudoers is kept):"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  popd
EOT
