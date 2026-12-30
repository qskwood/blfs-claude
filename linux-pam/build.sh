#!/bin/bash
# Linux-PAM 1.7.4
# https://www.linuxfromscratch.org/blfs/view/systemd/postlfs/linux-pam.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "linux-pam: stopped at line $LINENO: do not install"' ERR
stop() { echo "linux-pam: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=Linux-PAM-1.7.4
TARBALL=$PKG.tar.xz
URL=https://github.com/linux-pam/linux-pam/releases/download/v1.7.4/$TARBALL
SHA256=c343f85891c6fbdd039599612a63144a4c6ebc1b74cad7cfd1e49315d67c0ab2
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/linux-pam}

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget -O "$TARBALL" "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

DOCS=$PKG-docs.tar.xz
[ -e "$TOP/$DOCS" ] || wget -O "$TOP/$DOCS" "https://anduin.linuxfromscratch.org/BLFS/Linux-PAM/$DOCS"
echo "088eb49644dc25e3a803ffb81b6b3ccdafa3a8d833b0706f8d5f69fd9c77099b  $TOP/$DOCS" | sha256sum -c

mkdir build
cd build
meson setup .. --prefix=/usr --buildtype=release -D docdir=/usr/share/doc/$PKG
ninja

# The tests need an /etc/pam.d/other file, so give them a private copy of /etc
STAGE=$(mktemp -d)
trap 'chmod -R u+w "$STAGE"; rm -rf "$STAGE"' EXIT
cp -a /etc "$STAGE/etc" 2> /dev/null || true
mkdir -p "$STAGE/etc/pam.d"
printf '%s required pam_deny.so\n' auth account password session > "$STAGE/etc/pam.d/other"
unshare --user --map-root-user --map-auto --mount \
  sh -c 'mount --bind "$1/etc" /etc && ninja test' sh "$STAGE" 2>&1 | tee "$KEEP/ninja-test.log"
grep -qE '^Fail: +0' "$KEEP/ninja-test.log"

# Trial install into a temporary folder, for the file list
DESTDIR=$STAGE/new ninja install > /dev/null
tar -C "$STAGE/new" --no-same-owner -xf "$TOP/$DOCS"
(cd "$STAGE/new" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install (this alone changes nothing about how you log in):"
cat <<EOT
  pushd $TOP/$PKG/build
  sudo ninja install
  sudo chmod -v 4755 /usr/sbin/unix_chkpwd
  sudo tar -C / --no-same-owner -xf $TOP/$DOCS
  popd
EOT
