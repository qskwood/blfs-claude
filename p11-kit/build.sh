#!/bin/bash
# p11-kit 0.26.5, BLFS 13.1-systemd
# https://www.linuxfromscratch.org/blfs/view/stable-systemd/postlfs/p11-kit.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=p11-kit-0.26.5
TARBALL=$PKG.tar.xz
MD5=308306e889850bff08fae74ae7897a21
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/p11-kit

pkgconf --exists libtasn1 || { echo "Install libtasn1 first"; exit 1; }

mkdir -p "$KEEP"
cd "$TOP"
echo "$MD5  $TARBALL" | md5sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

# Replace the placeholder hook so p11-kit refreshes certificates with make-ca
sed '20,$ d' -i trust/trust-extract-compat
cat >> trust/trust-extract-compat << "EOF"
# Copy existing anchor modifications to /etc/ssl/local
/usr/libexec/make-ca/copy-trust-modifications

# Update trust stores
/usr/sbin/make-ca -r
EOF

mkdir p11-build
cd p11-build
meson setup ..            \
      --prefix=/usr       \
      --buildtype=release \
      -D trust_paths=/etc/pki/anchors
ninja
ninja test 2>&1 | tee "$KEEP/test.log"

# Trial install into a temporary folder, only to record the file list
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DESTDIR="$STAGE" ninja install
mkdir -p "$STAGE/usr/bin"
ln -sfv /usr/libexec/p11-kit/trust-extract-compat "$STAGE/usr/bin/update-ca-certificates"
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG/p11-build
  sudo ninja install
  sudo ln -sfv /usr/libexec/p11-kit/trust-extract-compat /usr/bin/update-ca-certificates
  popd
EOF
