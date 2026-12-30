#!/bin/bash
# make-ca 1.16.1, BLFS 13.1-systemd
# https://www.linuxfromscratch.org/blfs/view/stable-systemd/postlfs/make-ca.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=make-ca-1.16.1
TARBALL=$PKG.tar.gz
MD5=bf9cea2d24fc5344d4951b49f275c595
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/make-ca

command -v trust > /dev/null || { echo "Install p11-kit first"; exit 1; }

mkdir -p "$KEEP"
cd "$TOP"
echo "$MD5  $TARBALL" | md5sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

# Book's fix: drop mktemp's deprecated -t option
sed '/mktemp/s/-t //' -i make-ca

# There is nothing to compile, and the package has no tests

# Trial install into a temporary folder, only to record the file list
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  sudo install -vdm755 /etc/ssl/local
  popd
Then download the certificates and turn on weekly updates:
  sudo /usr/sbin/make-ca -g
  sudo systemctl enable --now update-pki.timer
EOF
