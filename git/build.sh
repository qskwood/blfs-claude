#!/bin/bash
# git 2.98.0
# https://www.linuxfromscratch.org/blfs/view/systemd/general/git.html
# Needs curl installed first. Built without Rust, which is optional until Git 3.0.
# Run as lfs. Builds, tests and lists the files; the real install is manual.
# "build.sh recheck" repeats only the part after the tests.
set -eEo pipefail
trap 'echo "git: stopped at line $LINENO: do not install"' ERR
stop() { echo "git: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
V=2.98.0
PKG=git-$V
URL=https://www.kernel.org/pub/software/scm/git
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/git}
HERE=$(cd "$(dirname "$0")" && pwd)
JOBS=$(nproc)

command -v curl > /dev/null || stop "install curl first"
mkdir -p "$KEEP"
cd "$TOP"
for f in $PKG git-manpages-$V git-htmldocs-$V; do
  [ -e $f.tar.xz ] || wget $URL/$f.tar.xz
done
sha256sum -c <<SUMS
e47d8a27b093a7f1c3bb7dd0b11af9a9f187b14b62349033f45e7e3c7ad15725  $PKG.tar.xz
36be2202577841bf61fbf5c7fe52bc82e9ad0656df4d01633353396c0df2b39d  git-manpages-$V.tar.xz
4e60669613ddf2a06ffb68f8ea2d7010b2292133c07f25aece3552f13d365ab9  git-htmldocs-$V.tar.xz
SUMS
if [ "$1" != recheck ]; then
rm -rf $PKG
tar -xf $PKG.tar.xz
cd $PKG

./configure --prefix=/usr                   \
            --with-gitconfig=/etc/gitconfig \
            --with-python=python3           \
            --with-libpcre2
# In a file, so that "sudo make install" uses it too
echo "NO_RUST = 1" > config.mak
make -j"$JOBS"
else
cd $PKG
fi

# The tests write many small files, so keep those in memory (/tmp)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
if [ "$1" != recheck ]; then
echo "Running the tests. Output goes to $KEEP/make-test.log"
GIT_UNZIP=nonexist make -j"$JOBS" -k test GIT_TEST_OPTS="--root=$WORK" > "$KEEP/make-test.log" 2>&1 || true
fi
# If every test passes, git prints the totals and deletes its results folder.
# If any fail, the folder stays and has to be totalled here
if [ -d t/test-results ]; then
  make -s -C t aggregate-results > "$KEEP/results.txt" 2>&1 || true
else
  grep -E '^(fixed|success|failed|broken|total) +[0-9]+$' "$KEEP/make-test.log" | tail -5 > "$KEEP/results.txt" || true
fi
cat "$KEEP/results.txt"
TOTAL=$(awk '$1=="total" {print $2}' "$KEEP/results.txt")
[ "${TOTAL:-0}" -gt 20000 ] || stop "the tests did not finish"
# Repeat each failed test script on its own
BAD=
for t in $(sed -n 's/^failed test(s): *//p' "$KEEP/results.txt"); do
  if (cd t && GIT_UNZIP=nonexist sh ./"$t"-*.sh --root="$WORK") >> "$KEEP/make-test.log" 2>&1
  then echo "$t: passed when repeated on its own"
  else BAD="$BAD $t"; fi
done
[ -z "$BAD" ] || stop "TESTS FAILED:$BAD"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$WORK/stage
mkdir -p "$STAGE/usr/share/man"
make DESTDIR="$STAGE" perllibdir=/usr/lib/perl5/5.44/site_perl install > /dev/null
tar -xf ../git-manpages-$V.tar.xz -C "$STAGE/usr/share/man" --no-same-owner --no-overwrite-dir
bash "$HERE/install-docs.sh" "$STAGE" > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Try the new git without touching your settings
export HOME=$WORK/home GIT_EXEC_PATH=$STAGE/usr/libexec/git-core
mkdir "$HOME"
G=$STAGE/usr/bin/git
"$G" --version
[ "$("$G" --version)" = "git version $V" ] || stop "wrong version"
"$G" config --global user.name Test
"$G" config --global user.email test@localhost
"$G" config --global init.defaultBranch main
"$G" init -q "$WORK/r"
cd "$WORK/r"
echo "hello 42" > a
"$G" add a
"$G" commit -qm first
[ "$("$G" grep -P 'hello \d+')" = "a:hello 42" ] || stop "git grep -P does not work"
"$G" clone -q "$WORK/r" "$WORK/r2"
"$G" -C "$WORK/r2" fsck --strict
"$G" ls-remote https://git.kernel.org/pub/scm/git/git.git refs/tags/v$V | grep -q refs/tags/v$V || stop "HTTPS access failed"
cd /

echo
echo "Checks passed: commits, clones, searches and HTTPS access work"
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make perllibdir=/usr/lib/perl5/5.44/site_perl install
  sudo tar -xf ../git-manpages-$V.tar.xz -C /usr/share/man --no-same-owner --no-overwrite-dir
  sudo bash $KEEP/install-docs.sh
  popd
EOT
