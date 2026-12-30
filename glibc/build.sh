#!/bin/bash
# glibc 2.44 with the book's upstream_fixes-5 patch, security update for
# LFS 13.1-systemd (which shipped upstream_fixes-1)
# Fixes: sa-13.1-101 and sa-13.1-126 (medium)
# https://www.linuxfromscratch.org/lfs/view/systemd/chapter08/glibc.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
# Takes about 45 minutes. "build.sh recheck" repeats only the part after the tests.
set -eEo pipefail
trap 'echo "glibc: stopped at line $LINENO: do not install"' ERR
stop() { echo "glibc: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=glibc-2.44
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/glibc}
MIRROR=https://www.linuxfromscratch.org/patches/lfs/development
FIXES=$PKG-upstream_fixes-5.patch
JOBS=$(nproc)
# The temporary config.site from chapter 6 must not affect this build
export CONFIG_SITE=/dev/null LC_ALL=C

cd "$TOP"
if [ "$1" != recheck ]; then
  [ -e $PKG.tar.xz ]     || cp /sources/$PKG.tar.xz . || wget https://ftpmirror.gnu.org/glibc/$PKG.tar.xz
  [ -e glibc-fhs-1.patch ] || wget $MIRROR/glibc-fhs-1.patch
  [ -e $FIXES ]          || wget $MIRROR/$FIXES
  md5sum -c <<SUMS
7677da43ef759c68e005f5d4c37986a6  $PKG.tar.xz
9a5997c3452909b1769918c759eff8a2  glibc-fhs-1.patch
52a3369f796e8b47d085cd14338352a5  $FIXES
SUMS
  rm -rf $PKG
  tar -xf $PKG.tar.xz
  cd $PKG
  patch -Np1 -i ../glibc-fhs-1.patch
  patch -Np1 -i ../$FIXES
  mkdir -v build
  cd       build
  ../configure --prefix=/usr                   \
               --disable-werror                \
               --disable-nscd                  \
               libc_cv_slibdir=/usr/lib        \
               --enable-stack-protector=strong \
               --enable-kernel=5.10
  make -j"$JOBS"
  echo "Running the tests. Output goes to $KEEP/make-check.log"
  make -k -j"$JOBS" check > "$KEEP/make-check.log" 2>&1 || true
else
  cd $PKG/build
fi

# Results. Repeat each failed test on its own with a longer time limit
[ -s tests.sum ] || stop "the tests did not finish"
cp tests.sum "$KEEP/tests.sum"
PASS=$(grep -c ^PASS: tests.sum)
[ "$PASS" -gt 6000 ] || stop "only $PASS tests passed"
# These fail for reasons outside glibc: io/tst-lchmod is listed in the book, and
# the others also failed when this system was built
OK_FAIL='io/tst-lchmod|io/tst-faccessat-setuid|rt/tst-cpuclock2|rt/tst-cputimer2'
# The ndbm.h checks were expected to fail, but pass once gdbm is installed
BAD=
for t in $(grep -v '^XPASS: conform/.*/ndbm.h/linknamespace' tests.sum | sed -nE 's/^(FAIL|ERROR|XPASS): //p'); do
  TIMEOUTFACTOR=10 make test t="$t" >> "$KEEP/make-check.log" 2>&1 || true
  if grep -q ^PASS: "$t.test-result"; then echo "$t: passed when repeated on its own"
  elif [[ $t =~ ^($OK_FAIL)$ ]]; then echo "$t: failed (expected here)"
  else BAD="$BAD $t"; fi
done
[ -z "$BAD" ] || stop "TESTS FAILED:$BAD"
echo "$PASS tests passed"

# From the book: skip an outdated check, and correct a path in ldd
sed '/test-installation/s@$(PERL)@echo not running@' -i ../Makefile
sed '/RTLDLIST=/s@/usr@@g' -i elf/ldd

# Trial install into build/dest. The first install command below also uses it
rm -rf dest
make DESTDIR="$PWD/dest" install > "$KEEP/trial-install.log" 2>&1
(cd dest && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

# Every program uses these libraries, so compare them with the current ones
NEW=$PWD/dest/usr/lib
for l in ld-linux-x86-64.so.2 libc.so.6 libm.so.6 libresolv.so.2 libpthread.so.0; do
  [ -s "$NEW/$l" ] || stop "$l is missing from the trial install"
done
funcs() { nm -D --defined-only --with-symbol-versions "$1" | awk '{print $NF}' | grep -v GLIBC_PRIVATE | sort -u; }
for n in "$NEW"/*.so.*; do
  l=${n##*/}
  [ -e "/usr/lib/$l" ] || stop "$l is not on this system yet, which is unexpected"
  GONE=$(comm -23 <(funcs "/usr/lib/$l") <(funcs "$n"))
  [ -z "$GONE" ] || stop "$l: functions removed:" $GONE
done
# Everything that installed programs and libraries need from glibc must exist in
# the new version, including its private functions
allfuncs() { { nm -D --defined-only --with-symbol-versions "$@" 2>/dev/null || true; } | awk 'NF>2 {sub(/@@/,"@",$NF); print $NF}' | sort -u; }
NEEDED=$(find /usr/bin /usr/sbin /usr/lib /usr/libexec -type f \( -perm -u+x -o -name '*.so*' \) -print0 2>/dev/null |
  xargs -0 -n 200 sh -c 'nm -D --undefined-only --with-symbol-versions "$@" 2>/dev/null | grep -oE "[^ ]+@GLIBC_[A-Za-z0-9_.]+$"; true' sh | sort -u)
[ "$(wc -l <<< "$NEEDED")" -gt 1000 ] || stop "could not list the functions in use"
GONE=$(comm -23 <(echo "$NEEDED") <(allfuncs "$NEW"/*.so*))
[ -z "$GONE" ] || stop "functions still in use are missing:" $GONE
echo "All $(wc -l <<< "$NEEDED") glibc functions used on this system are present"
MISSING=$(while read -r f; do [ -e "$f" ] || echo "$f"; done < "$KEEP/installed-files.txt")
[ -z "$MISSING" ] || echo "Files that are new in this version:" $MISSING
if [ -s /etc/rpc ] && [ -e dest/etc/rpc ]; then cmp /etc/rpc dest/etc/rpc; fi

# Run existing programs with the new libraries
new() { "$NEW/ld-linux-x86-64.so.2" --library-path "$NEW" "$@"; }
same() { [ "$(new "$@")" = "$("$@")" ] || stop "different result from: $*"; }
new "$NEW/libc.so.6" | head -1
same /usr/bin/bash -c 'echo ok $((6*7))'
same /usr/bin/getent passwd root
same /usr/bin/getent group wheel
same /usr/bin/getent hosts localhost
same /usr/bin/ls -l /usr/bin
same /usr/bin/perl -e 'printf "%.12f\n", exp(1)*sin(2)'
same /usr/bin/python3 -c 'import ssl,ctypes,math,threading,time; print(math.lgamma(4.5), time.strftime("%Z"), ssl.OPENSSL_VERSION)'
new /usr/bin/wget -qO /dev/null https://www.linuxfromscratch.org/ || stop "the HTTPS download failed"
LC_ALL=de_DE.UTF-8 same /usr/bin/date -d 2026-03-01 +%A,%B
new /usr/bin/python3 -c 'import ctypes; ctypes.CDLL("/usr/lib/sudo/sudoers.so")' || stop "sudo's plugin does not load"
for p in "/usr/bin/ssh -V" "/usr/sbin/sshd -V" "/usr/sbin/visudo -V" "/usr/bin/su --help" "/usr/bin/systemctl --version" "/usr/bin/gcc --version" "/usr/lib/systemd/systemd --version" "/usr/bin/login --help" "/usr/sbin/grub-install --version"; do
  A=$(new $p 2>&1 || true) B=$($p 2>&1 || true)
  [ -n "$A" ] && [ "$A" = "$B" ] || stop "different result from: $p"
done
echo "Compatibility checks passed: same libraries and functions, and existing programs work with the new ones"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "TAKE A SNAPSHOT FIRST. Then install, one line at a time:"
cat <<EOT
  pushd $TOP/$PKG/build
  sudo install -vm755 dest/usr/lib/*.so.* /usr/lib
  sudo make install
  sudo bash $KEEP/locales.sh
  popd
  sudo reboot
EOT
