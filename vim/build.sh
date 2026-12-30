#!/bin/bash
# vim 9.2.1629, security update for LFS 13.1-systemd (which shipped 9.2.1025)
# Fixes: sa-13.1-065, -086, -110, and Vim's own advisories up to 2026-12-27
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/vim.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=vim-9.2.1629
TARBALL=$PKG.tar.gz
URL=https://github.com/vim/vim/archive/v9.2.1629/vim-9.2.1629.tar.gz
SHA256=d26fbef63a35f66018ef56f5b6fa910dc0c188977e198b6aa8173f51a67fd57e
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/vim

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget -O "$TARBALL" "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

# Test first, with Vim's default location for the system vimrc, which doesn't
# exist here. Otherwise the tests read your /etc/vimrc, and one of them hangs.
./configure --prefix=/usr
make -j"$(nproc)"

# The book leaves out one test file that needs the network. The tests send
# control codes to the screen, so their output only goes to the log.
sed '/test_plugin_glvs/d' -i src/testdir/Make_all.mak
echo "Running Vim's tests (about 10 minutes, no output)..."
TERM=xterm-256color LANG=en_US.UTF-8 timeout --foreground 25m make -j1 test &> "$KEEP/vim-test.log" || true
# Vim retries unreliable tests, so go by its final result, not every error logged.
# Tests that failed for good are listed in test.log.
RESULT=$(grep -aE -A2 '^Executed: +[0-9]+ Tests' "$KEEP/vim-test.log" || true)
[ -n "$RESULT" ] || { echo "The tests did not finish: see $KEEP/vim-test.log"; exit 1; }
echo "$RESULT"
if ! grep -qE '^ *Failed: +0 Tests' <<< "$RESULT"; then
  # The book lists these two as known to fail on some systems
  BAD=$(grep -ahoE 'Found errors in Test_[A-Za-z0-9_]+' src/testdir/test.log | awk '{print $NF}' | sort -u |
        grep -vxE 'Test_client_server_stopinsert|Test_popup_setbuf' || true)
  [ -s src/testdir/test.log ] && [ -z "$BAD" ] || { echo "TESTS FAILED:" $BAD; exit 1; }
fi

# Now build the version to install, which uses /etc/vimrc as in the book
echo '#define SYS_VIMRC_FILE "/etc/vimrc"' >> src/feature.h
make -j"$(nproc)"
src/vim --version | grep -q 'system vimrc file: "/etc/vimrc"'

# Trial install into a temporary folder, only to record the file list
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install (your /etc/vimrc and the vi link stay as they are):"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  sudo ln -sfnv ../vim/vim92/doc /usr/share/doc/$PKG
  popd
EOF
