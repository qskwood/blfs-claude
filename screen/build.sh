#!/bin/bash
# screen 5.0.4
# https://www.linuxfromscratch.org/blfs/view/systemd/general/screen.html
# Changed from the book: installed without root's powers (setuid), which have been
# behind several of its security holes. They are only needed to share a session
# between different users. systemd creates /run/screen at boot instead.
# The sample /etc/screenrc is also changed: see below.
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "screen: stopped at line $LINENO: do not install"' ERR
stop() { echo "screen: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=screen-5.0.4
TARBALL=$PKG.tar.gz
URL=https://ftpmirror.gnu.org/screen/$TARBALL
SHA256=8abd465f20e7f5e0eb506557bfdb8f9dea411667a34403aad20b6391c718aa21
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/screen}
JOBS=$(nproc)

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
# An interrupted test run can leave read-only folders behind
[ ! -d "$PKG" ] || chmod -R u+w "$PKG" 2> /dev/null || true
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr                   \
            --infodir=/usr/share/info       \
            --mandir=/usr/share/man         \
            --disable-pam                   \
            --enable-socket-dir=/run/screen \
            --with-pty-group=5              \
            --with-system_screenrc=/etc/screenrc
sed -i -e "s%/usr/local/etc/screenrc%/etc/screenrc%" {etc,doc}/*
# Turn off seven lines of the sample settings: three use commands this version
# does not have, and four stop screen from restoring an xterm when you leave it
sed -i -E '/^(deflogin|bind [IO] login|term(cap|info) xterm( .is=|\|xterms))/s/^/#/' etc/etcscreenrc
[ "$(grep -cE '^#(deflogin|bind [IO] login|term(cap|info) xterm( .is=|\|xterms))' etc/etcscreenrc)" = 7 ] ||
  stop "etc/etcscreenrc is not as expected"
sed -i 's/chmod 4755/chmod 0755/' Makefile
grep -q 'chmod 0755 .*SCREEN' Makefile
if grep -q 4755 Makefile; then stop "Makefile still installs screen setuid"; fi
make -j"$JOBS"
echo 'd /run/screen 1777 root root -' > screen-tmpfiles.conf
# This package has no tests

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install 2>&1 > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"
printf '%s\n' /etc/screenrc /usr/lib/tmpfiles.d/screen.conf >> "$KEEP/installed-files.txt"
[ -z "$(find "$STAGE" -perm /6000)" ] || stop "something is setuid"
# Start a session, run a command in it, and close it
mkdir -m 700 "$STAGE/s"
export SCREENDIR=$STAGE/s
S=$STAGE/usr/bin/screen
"$S" -c etc/etcscreenrc -dmS trial bash -c "echo works > '$STAGE/out'; sleep 30"
sleep 2
[ "$(cat "$STAGE/out")" = works ] || stop "the session did not run"
LIST=$("$S" -ls || true)
grep -q trial <<< "$LIST" || stop "the session is not listed"
"$S" -S trial -X quit
unset SCREENDIR

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  sudo install -v -m644 etc/etcscreenrc /etc/screenrc
  sudo install -v -m644 screen-tmpfiles.conf /usr/lib/tmpfiles.d/screen.conf
  sudo systemd-tmpfiles --create screen.conf
  popd
EOT
