#!/bin/bash
# sudo 1.9.17p2, BLFS 13.1-systemd
# https://www.linuxfromscratch.org/blfs/view/stable-systemd/postlfs/sudo.html
# Run as lfs. Installing is a separate step, as root.
set -eo pipefail
PKG=sudo-1.9.17p2
KEEP=/sources/blfs/keep/sudo

cd /sources/blfs
echo "dcbf46f739ae06b076e1a11cbb271a10  $PKG.tar.gz" | md5sum -c
rm -rf "$PKG"
tar -xf "$PKG.tar.gz"
cd "$PKG"

# Book's fix for building with OpenSSL 4
sed -e 's/\([->.a-zA-Z_]*\)->length/ASN1_STRING_length(\1)/' \
    -i lib/iolog/hostcheck.c

./configure --prefix=/usr         \
            --libexecdir=/usr/lib \
            --with-secure-path    \
            --with-env-editor     \
            --docdir=/usr/share/doc/$PKG \
            --with-passprompt="[sudo] password for %p: "
make
env LC_ALL=C make check 2>&1 | tee "$KEEP/make-check.log"

echo "Built. To install, as root: pushd /sources/blfs/$PKG && make install; popd"

