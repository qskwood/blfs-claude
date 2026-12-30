#!/bin/bash
# CMake 4.5.2
# https://www.linuxfromscratch.org/blfs/view/systemd/general/cmake.html
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "cmake: stopped at line $LINENO: do not install"' ERR
stop() { echo "cmake: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=cmake-4.5.2
TARBALL=$PKG.tar.gz
URL=https://cmake.org/files/v4.5/$TARBALL
SHA256=643d30d1e939eaf827a9a8c4f1ec3ff67c2f6df9f8b90dc523f2c37eb545a2a7
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/cmake}
JOBS=$(nproc)

for l in libarchive libuv; do pkgconf --exists $l || stop "install $l first"; done
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
[ ! -d "$PKG" ] || chmod -R u+w "$PKG" 2> /dev/null || true
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

# Install libraries in /usr/lib, not /usr/lib64
sed -i '/"lib64"/s/64//' Modules/GNUInstallDirs.cmake
./bootstrap --prefix=/usr        \
            --parallel="$JOBS"   \
            --system-libs        \
            --mandir=/share/man  \
            --no-system-jsoncpp  \
            --no-system-cppdap   \
            --no-system-librhash \
            --docdir=/share/doc/$PKG
make -j"$JOBS"
# RunCMake.FindPkgConfig is known to fail with pkgconf 3, says the book
bin/ctest -j"$JOBS" 2>&1 | tee "$KEEP/ctest.log" || true
grep -E '^[0-9]+% tests passed' "$KEEP/ctest.log"
FAILED=$(sed -n '/The following tests FAILED/,$p' "$KEEP/ctest.log" | grep -E '^\s*[0-9]+ - ' | grep -v 'RunCMake.FindPkgConfig ' || true)
[ -z "$FAILED" ] || { echo "$FAILED"; stop "tests failed"; }

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"
ldd "$STAGE/usr/bin/cmake" | grep -E 'libarchive|libuv|libcurl' > /dev/null || stop "does not use the system libraries"
# Build and run a small project with the new program
mkdir "$STAGE/p"
cat > "$STAGE/p/CMakeLists.txt" <<'E'
cmake_minimum_required(VERSION 3.20)
project(hello C CXX)
include(GNUInstallDirs)
find_package(ZLIB REQUIRED)
find_package(CURL REQUIRED)
add_executable(hello hello.c)
target_link_libraries(hello ZLIB::ZLIB CURL::libcurl)
message(STATUS "libdir=${CMAKE_INSTALL_LIBDIR}")
E
cat > "$STAGE/p/hello.c" <<'E'
#include <stdio.h>
#include <zlib.h>
#include <curl/curl.h>
int main(void) { printf("works %d\n", zlibVersion() != 0 && curl_version() != 0); return 0; }
E
"$STAGE/usr/bin/cmake" -S "$STAGE/p" -B "$STAGE/p/b" -G Ninja -DCMAKE_INSTALL_PREFIX=/usr > "$STAGE/p/log"
grep 'libdir=lib$' "$STAGE/p/log" > /dev/null || stop "would install libraries in the wrong folder"
"$STAGE/usr/bin/cmake" --build "$STAGE/p/b" > /dev/null
[ "$("$STAGE/p/b/hello")" = "works 1" ] || stop "the test project failed"

echo
echo "Checks passed: $PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  popd
EOT
