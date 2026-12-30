#!/bin/bash
# dbus 1.16.6, security update for LFS 13.1-systemd (which shipped 1.16.2)
# Fixes: sa-13.1-123, sa-13.1-170 (high)
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/dbus.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=dbus-1.16.6
TARBALL=$PKG.tar.xz
URL=https://dbus.freedesktop.org/releases/dbus/$TARBALL
SHA256=b22886548ec21a2a8347b47f32f0b97ec911c4cac86c421dc1e9ac52ed4d354a
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/dbus

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

mkdir build
cd build
meson setup --prefix=/usr --buildtype=release --wrap-mode=nofallback ..
ninja
ninja test 2>&1 | tee "$KEEP/test.log"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DESTDIR="$STAGE" ninja install
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# This replaces a library in use, so check that existing programs can use it:
# same library name, and every public function is still there. (Private symbols
# carry the exact version and are only used by D-Bus's own programs.)
soname() { readelf -d "$1" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p'; }
funcs()  { nm -D --defined-only "$1" | awk '{print $NF}' | grep '@@\?LIBDBUS_1_' | sort -u; }
OLD=/usr/lib/libdbus-1.so.3
NEW=$STAGE/usr/lib/libdbus-1.so.3
[ "$(soname $OLD)" = "$(soname "$NEW")" ] || { echo "Library name changed: do not install"; exit 1; }
[ "$(funcs "$NEW" | wc -l)" -gt 100 ]
GONE=$(comm -23 <(funcs $OLD) <(funcs "$NEW"))
[ -z "$GONE" ] || { echo "Functions removed, do not install:" $GONE; exit 1; }

# Start a private copy of the new daemon and send it a real message
LD_LIBRARY_PATH=$STAGE/usr/lib timeout 20 "$STAGE/usr/bin/dbus-run-session" \
  --dbus-daemon="$STAGE/usr/bin/dbus-daemon" -- \
  "$STAGE/usr/bin/dbus-send" --session --print-reply --dest=org.freedesktop.DBus \
  / org.freedesktop.DBus.ListNames | grep -q 'string "org.freedesktop.DBus"'
echo "Compatibility checks passed"

# Show any difference in the settings and service files (none is normal)
for f in usr/share/dbus-1/system.conf usr/share/dbus-1/session.conf \
         usr/lib/systemd/system/dbus.service usr/lib/systemd/system/dbus.socket; do
  diff -u "/$f" "$STAGE/$f" || echo "NOTE: $f differs from the installed one"
done

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG/build
  sudo ninja install
  sudo ln -sfv /etc/machine-id /var/lib/dbus
  popd
Then reboot straight away. Don't restart D-Bus by hand.
EOF
