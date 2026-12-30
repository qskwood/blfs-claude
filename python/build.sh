#!/bin/bash
# Python 3.14.11, security update for LFS 13.1-systemd (which shipped 3.14.7)
# Fixes: sa-13.1-044 (critical), 088, 089 and 173, except for one: poplib in the
# 3.14 series still accepts control characters in POP3 commands.
# https://www.linuxfromscratch.org/lfs/view/13.1-systemd/chapter08/Python.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
VER=3.14.11
PKG=Python-$VER
TARBALL=$PKG.tar.xz
DOCS=python-$VER-docs-html.tar.bz2
PATCH=Python-3.14.8-openssl_4-1.patch      # OpenSSL 4 support; also fits 3.14.11
TOP=${TOP:-/sources/blfs}
KEEP=$TOP/keep/python

mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "https://www.python.org/ftp/python/$VER/$TARBALL"
[ -e "$DOCS" ]    || wget "https://www.python.org/ftp/python/doc/$VER/$DOCS"
[ -e "$PATCH" ]   || wget "https://www.linuxfromscratch.org/patches/downloads/Python/$PATCH"
sha256sum -c <<EOF
700b6544c39dab58dcde2d9358e77a3408995aa1bf9fa6eb51105432fe4e6335  $TARBALL
e5e73fae8f0490d876e80d52cbbc40e18f70b87f046c3fbb89ef3ee784ae982a  $DOCS
707a0c457192ac2f3b5b8a51481bc5ebd12db22d57c1dbe0256138ee6e070792  $PATCH
EOF
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

patch -Np1 -i "../$PATCH"
./configure --prefix=/usr          \
            --enable-shared        \
            --with-system-expat    \
            --enable-optimizations \
            --without-static-libpython
make -j"$(nproc)"

# Uses every core. Python retries failed tests, so go by its final result.
make test TESTOPTS="--timeout 120" < /dev/null 2>&1 | tee "$KEEP/test.log" || true
RESULT=$(grep -a '^Result: ' "$KEEP/test.log" | tail -1)
[[ "$RESULT" =~ ^Result:\ (.*\ then\ )?SUCCESS$ ]] ||
  { echo "TESTS FAILED: ${RESULT:-no result}, see $KEEP/test.log"; exit 1; }

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
# (pip separately: it would try to replace the installed one, which needs root)
{ make DESTDIR="$STAGE" ENSUREPIP=no install &&
  LD_LIBRARY_PATH=$PWD ENSUREPIP_OPTIONS=install PYTHONPATH=$(echo "$PWD"/Lib/ensurepip/_bundled/pip-*.whl) \
    ./python -m pip install --root "$STAGE" --prefix /usr --ignore-installed --no-index --no-cache-dir \
    "$PWD"/Lib/ensurepip/_bundled/pip-*.whl; } &> "$KEEP/trial-install.log" ||
  { tail "$KEEP/trial-install.log"; echo "The trial install failed"; exit 1; }
install -dm755 "$STAGE/usr/share/doc/python-$VER/html"
tar --strip-components=1 --no-same-owner --no-same-permissions \
    -C "$STAGE/usr/share/doc/python-$VER/html" -xf "../$DOCS"
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

cd "$STAGE"        # setuptools does not work from inside Python's source folder
# Try the new Python with a copy of the packages you already have installed
LIB=lib/python3.14
cp -rn "/usr/$LIB/site-packages/." "$STAGE/usr/$LIB/site-packages/"
NEW() {
  env LD_LIBRARY_PATH="$STAGE/usr/lib" PYTHONHOME="$STAGE/usr" PYTHONDONTWRITEBYTECODE=1 \
      "$STAGE/usr/bin/python3.14" "$@"
}
[ "$(NEW -c 'import platform; print(platform.python_version())')" = "$VER" ]
NEW -c 'import _ssl; assert _ssl.__file__.startswith("'"$STAGE"'")'
MODS() { (cd "$1/usr/$LIB/lib-dynload" && ls -- *.so) | sort; }
GONE=$(comm -23 <(MODS "") <(MODS "$STAGE"))
[ -z "$GONE" ] || { echo "Modules missing from the new build, do not install:" $GONE; exit 1; }
NEW -c 'import ssl, ctypes, lzma, bz2, zlib, uuid, readline, curses, pyexpat'
NEW -c 'import urllib.request as u
assert u.urlopen("https://www.linuxfromscratch.org/", timeout=20).status == 200'
for m in setuptools wheel packaging flit_core pip; do NEW -c "import $m"; done
NEW -c 'import jinja2, markupsafe._speedups
assert jinja2.Template("{{ a }}").render(a="ok") == "ok"'
mkdir "$STAGE/m"
echo 'int main(void) { return 0; }' > "$STAGE/m/t.c"
printf "project('t', 'c')\nexecutable('t', 't.c')\n" > "$STAGE/m/meson.build"
NEW /usr/bin/meson setup "$STAGE/m/build" "$STAGE/m" > "$STAGE/m/log" 2>&1 &&
  env LD_LIBRARY_PATH= ninja -C "$STAGE/m/build" >> "$STAGE/m/log" 2>&1 && "$STAGE/m/build/t" ||
  { cat "$STAGE/m/log"; echo "Meson does not work with this version: do not install"; exit 1; }
echo "Compatibility checks passed: HTTPS, Meson and your installed packages"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  sudo install -v -dm755 /usr/share/doc/python-$VER/html
  sudo tar --strip-components=1 --no-same-owner --no-same-permissions \\
    -C /usr/share/doc/python-$VER/html -xf ../$DOCS
  popd
EOF
