#!/bin/bash
# gnutls 3.8.14, lets GnuPG fetch keys securely
# https://www.linuxfromscratch.org/blfs/view/systemd/postlfs/gnutls.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "gnutls: stopped at line $LINENO: do not install"' ERR
stop() { echo "gnutls: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=gnutls-3.8.14
TARBALL=$PKG.tar.xz
URL=https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/$TARBALL
SHA256=7e2d258071f5db9620aa7ff34259331d004f7beafa3eb18560cfaf60acfbf02a
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/gnutls}
JOBS=$(nproc)

pkgconf --exists nettle || stop "install nettle first"
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr \
            --docdir=/usr/share/doc/$PKG \
            --with-default-trust-store-pkcs11="pkcs11:"
make -j"$JOBS"
make -j"$JOBS" check 2>&1 | tee "$KEEP/make-check.log"
grep -E '^(# PASS: +|All )[1-9]' "$KEEP/make-check.log" > /dev/null || stop "the tests did not run"
if grep -E '^# (FAIL|ERROR|XPASS): +[1-9]' "$KEEP/make-check.log"; then stop "tests failed"; fi

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Connect to a real site, checking its certificate against the system's list
export LD_LIBRARY_PATH=$STAGE/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
"$STAGE/usr/bin/gnutls-cli" www.gnupg.org < /dev/null > "$STAGE/log" 2>&1 || { tail -5 "$STAGE/log"; stop "could not connect"; }
grep 'The certificate is trusted' "$STAGE/log" > /dev/null || stop "did not trust a good certificate"
if "$STAGE/usr/bin/gnutls-cli" expired.badssl.com < /dev/null > "$STAGE/log" 2>&1; then stop "accepted an expired certificate"; fi
unset LD_LIBRARY_PATH

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  popd
EOT
