#!/bin/bash
# systemd 261.6 with PAM (261.2 without it came with LFS 13.1)
# https://www.linuxfromscratch.org/blfs/view/systemd/general/systemd.html
# The newest 261 release, rather than the 262 in the development book. libcurl is
# left out so that it does not add download services that were not there before.
# shared-lib-tag gives the private libraries a new name: both versions would call
# them "261", and the running systemd must not load the new ones by mistake.
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "systemd: stopped at line $LINENO: do not install"' ERR
stop() { echo "systemd: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=systemd-261.6
TARBALL=$PKG.tar.gz
URL=https://github.com/systemd/systemd/archive/v261.6/$TARBALL
SHA256=b520125762e973a34ac91cb3ca1da1469d7d791927cf240b5eb4e900816472e2
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/systemd}

pkgconf --exists pam || stop "install Linux-PAM first"
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget -O "$TARBALL" "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

# Remove two groups this system does not have
sed -i -e 's/GROUP="render"/GROUP="video"/' \
       -e 's/GROUP="sgx", //' rules.d/50-udev-default.rules.in
mkdir build
cd build
meson setup ..                 \
      --prefix=/usr            \
      --buildtype=release      \
      -D default-dnssec=no     \
      -D firstboot=false       \
      -D install-tests=false   \
      -D ldconfig=false        \
      -D man=auto              \
      -D sysusers=false        \
      -D rpmmacrosdir=no       \
      -D homed=disabled        \
      -D mode=release          \
      -D pam=enabled           \
      -D pamconfdir=/etc/pam.d \
      -D dev-kvm-mode=0660     \
      -D nobody-group=nogroup  \
      -D sysupdate=disabled    \
      -D ukify=disabled        \
      -D libcurl=disabled      \
      -D shared-lib-tag=261.6  \
      -D docdir=/usr/share/doc/$PKG
ninja
ninja test 2>&1 | tee "$KEEP/ninja-test.log"
grep -qE '^Fail: +0' "$KEEP/ninja-test.log"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DESTDIR=$STAGE meson install --no-rebuild > /dev/null 2>&1
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"
[ -e "$STAGE/usr/lib/security/pam_systemd.so" ] || stop "pam_systemd.so was not built"
LD_LIBRARY_PATH=$STAGE/usr/lib/systemd:$STAGE/usr/lib "$STAGE/usr/bin/systemctl" --version | grep '^+PAM' > /dev/null || stop "built without PAM"
# Existing programs use these libraries, so check that nothing they need is gone
funcs() { nm -D --defined-only "$1" | awk '{print $NF}' | sort -u; }
for l in libsystemd.so.0 libudev.so.1; do
  [ "$(funcs "$STAGE/usr/lib/$l" | wc -l)" -gt 50 ] || stop "could not read $l"
  GONE=$(comm -23 <(funcs /usr/lib/$l) <(funcs "$STAGE/usr/lib/$l"))
  [ -z "$GONE" ] || stop "functions removed from $l: $GONE"
done
echo "Files that are new on this system:"
while read -r f; do [ -e "$f" ] || [ -L "$f" ] || echo "  $f"; done < "$KEEP/installed-files.txt" | grep -v /locale/ || true
echo "Settings in /etc that would change:"
grep '^/etc/' "$KEEP/installed-files.txt" | while read -r f; do
  if [ -f "$f" ] && ! cmp -s "$f" "$STAGE$f"; then echo "  $f"; fi
done

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG/build
  sudo ninja install
  sudo install -v -m644 /sources/blfs/keep/linux-pam/etc/pam.d/systemd-user /etc/pam.d/
  sudo systemctl daemon-reexec
  sudo systemctl restart systemd-logind
  popd
EOT
