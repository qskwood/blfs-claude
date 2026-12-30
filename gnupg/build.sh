#!/bin/bash
# gnupg 2.5.25
# https://www.linuxfromscratch.org/blfs/view/systemd/postlfs/gnupg.html
# Changed from the book: built without OpenLDAP (only for company key directories).
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "gnupg: stopped at line $LINENO: do not install"' ERR
stop() { echo "gnupg: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=gnupg-2.5.25
TARBALL=$PKG.tar.bz2
URL=https://www.gnupg.org/ftp/gcrypt/gnupg/$TARBALL
SHA256=cb92f9dd4815d2206682a0eb93e9dec884cf9bcead374ae6a7ca91df9f250091
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/gnupg}
JOBS=$(nproc)

pkgconf --exists gpg-error || stop "install libgpg-error first"
pkgconf --exists libassuan || stop "install libassuan first"
pkgconf --exists libgcrypt || stop "install libgcrypt first"
pkgconf --exists ksba || stop "install libksba first"
pkgconf --exists npth || stop "install npth first"
pkgconf --exists gnutls || stop "install gnutls first"
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

mkdir build
cd build
../configure --prefix=/usr        \
             --localstatedir=/var \
             --sysconfdir=/etc    \
             --disable-ldap       \
             --docdir=/usr/share/doc/$PKG
make -j"$JOBS"
make check 2>&1 | tee "$KEEP/make-check.log"
grep -E '^(# PASS: +|All )[1-9]' "$KEEP/make-check.log" > /dev/null || stop "the tests did not run"
if grep -E '^# (FAIL|ERROR|XPASS): +[1-9]' "$KEEP/make-check.log"; then stop "tests failed"; fi

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

ldd "$STAGE/usr/bin/dirmngr" | grep libgnutls > /dev/null || stop "built without GnuTLS"
# Use the new programs with a throwaway key
B=$STAGE/usr/bin L=$STAGE/usr/libexec
export GNUPGHOME=$STAGE/home PATH=$B:$PATH
mkdir -m700 "$GNUPGHOME"
printf '%s\n' "agent-program $B/gpg-agent" "keyboxd-program $L/keyboxd" > "$GNUPGHOME/gpg.conf"
trap 'gpgconf --kill all 2> /dev/null || true; rm -rf "$STAGE"' EXIT
G=("$B/gpg" --batch --quiet --pinentry-mode loopback --passphrase secret)
"${G[@]}" --quick-gen-key "Test <test@example.org>" default default never 2> /dev/null
echo "some text" > "$STAGE/f"
"${G[@]}" --armor --detach-sign "$STAGE/f"
"${G[@]}" --verify "$STAGE/f.asc" "$STAGE/f" 2> "$STAGE/log" || stop "a good signature was refused"
echo changed >> "$STAGE/f"
if "${G[@]}" --verify "$STAGE/f.asc" "$STAGE/f" 2> "$STAGE/log"; then stop "a bad signature was accepted"; fi
grep BAD "$STAGE/log" > /dev/null || stop "a bad signature was not reported"
"${G[@]}" --trust-model always -r test@example.org -o "$STAGE/f.gpg" --encrypt "$STAGE/f"
"${G[@]}" -o "$STAGE/f2" --decrypt "$STAGE/f.gpg" 2> /dev/null
cmp "$STAGE/f" "$STAGE/f2" || stop "encrypting and decrypting changed the file"

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG/build
  sudo make install
  popd
EOT
