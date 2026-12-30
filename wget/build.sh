#!/bin/bash
# wget 1.25.0, BLFS 13.1-systemd
# https://www.linuxfromscratch.org/blfs/view/stable-systemd/basicnet/wget.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=wget-1.25.0
TARBALL=$PKG.tar.gz
MD5=c70ba58b36f944e8ba1d655ace552881
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/wget

pkgconf --exists libpsl || { echo "Install libpsl first"; exit 1; }

mkdir -p "$KEEP"
cd "$TOP"
echo "$MD5  $TARBALL" | md5sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

# Book's fix for building with OpenSSL 4
NEW_LINE='#if !defined OPENSSL_NO_SSL3_METHOD '
NEW_LINE+='&& OPENSSL_VERSION_NUMBER < 0x40000000L'
sed -i "/SSL3/c $NEW_LINE" src/openssl.c

./configure --prefix=/usr      \
            --sysconfdir=/etc  \
            --with-ssl=openssl
make -j"$(nproc)"

# wget's Perl tests need the HTTP::Daemon module, which isn't installed.
# Run everything, allow failures with that one cause, and stop on any other.
make -j"$(nproc)" -k check 2>&1 | tee "$KEEP/make-check.log" || true
[ -s testenv/test-suite.log ] || { echo "The Python tests did not run"; exit 1; }
nomodule=0 bad=
for t in tests/*.trs testenv/*.trs fuzz/*.trs; do
  grep -qE '^:test-result: (FAIL|XPASS|ERROR)' "$t" || continue
  if grep -q "Can't locate HTTP/Daemon.pm" "${t%.trs}.log"; then
    nomodule=$((nomodule + 1))
  else
    bad="$bad ${t%.trs}"
  fi
done
echo "Perl tests that could not run without HTTP::Daemon: $nomodule"
[ -z "$bad" ] || { echo "REAL TEST FAILURES:$bad"; exit 1; }

# Trial install into a temporary folder, only to record the file list
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
echo "  pushd $TOP/$PKG && sudo make install; popd"
