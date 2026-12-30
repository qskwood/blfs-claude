#!/bin/bash
# curl 8.24.0
# https://www.linuxfromscratch.org/blfs/view/systemd/basicnet/curl.html
# Needs nghttp2 and libpsl installed first, and make-ca for certificates.
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eEo pipefail
trap 'echo "curl: stopped at line $LINENO: do not install"' ERR
stop() { echo "curl: $*: do not install"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=curl-8.24.0
TARBALL=$PKG.tar.xz
URL=https://curl.se/download/$TARBALL
SHA256=fc2186817a3966cc99567da5d7284bcd5ed0538d654a634f666ebeeeebe4b174
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/curl}
JOBS=$(nproc)

pkgconf --exists libnghttp2 || stop "install nghttp2 first"
pkgconf --exists libpsl     || stop "install libpsl first"
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr    \
            --disable-static \
            --with-openssl   \
            --with-ca-path=/etc/ssl/certs
make -j"$JOBS"

# Some tests are flaky (noted in the book), so repeat failed ones on their own
LOG=$KEEP/make-test.log
make test TFLAGS="-j$JOBS" 2>&1 | tee "$LOG" || true
SUMMARY=$(grep -E '^TESTDONE: [0-9]+ tests? out of [0-9]+ reported OK' "$LOG" | tail -1) || stop "the tests did not finish"
OK=$(awk '{print $2}' <<< "$SUMMARY")
[ "$OK" -gt 1000 ] || stop "only $OK tests ran"
BAD=
for t in $(sed -nE 's/^TESTFAIL: These test cases failed: //p' "$LOG" | tr -d ,); do
  if (cd tests && ./runtests.pl "$t") >> "$LOG" 2>&1; then echo "test $t: passed when repeated on its own"
  else BAD="$BAD $t"; fi
done
[ -z "$BAD" ] || stop "TESTS FAILED:$BAD"

# Trial install into a temporary folder, for the file list and the checks below
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
make DESTDIR="$STAGE" install > /dev/null
DOC=$STAGE/usr/share/doc/$PKG
mkdir -p "$DOC"
cp -R docs -T "$DOC"
rm -rf "$DOC/examples/.deps"
find "$DOC" \( -name Makefile\* -o -name \*.1 -o -name \*.3 -o -name CMakeLists.txt \) -delete
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

export LD_LIBRARY_PATH=$STAGE/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
C=$STAGE/usr/bin/curl
"$C" --version
for f in SSL HTTP2 PSL IDN; do "$C" --version | grep -qw "$f" || stop "$f support is missing"; done
[ "$("$C" -sS -o /dev/null -w '%{http_version} %{http_code}' https://curl.se/)" = "2 200" ] || stop "the HTTP/2 download failed"
# A local server with a certificate nobody trusts must be refused
CERT=$(mktemp -d)
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=localhost -addext subjectAltName=DNS:localhost \
  -keyout "$CERT/k" -out "$CERT/c" 2> /dev/null
openssl s_server -accept 127.0.0.1:44330 -key "$CERT/k" -cert "$CERT/c" -www > /dev/null 2>&1 &
SRV=$!
sleep 1
RC=0;  "$C" -sS --resolve localhost:44330:127.0.0.1 -o /dev/null https://localhost:44330/ 2> /dev/null || RC=$?
RC2=0; "$C" -sS --resolve localhost:44330:127.0.0.1 --cacert "$CERT/c" --capath /nonexistent -o /dev/null https://localhost:44330/ || RC2=$?
kill $SRV
rm -r "$CERT"
[ $RC = 60 ]  || stop "an untrusted certificate was not refused (result $RC)"
[ $RC2 = 0 ] || stop "a trusted certificate was not accepted (result $RC2)"
unset LD_LIBRARY_PATH

echo
echo "$SUMMARY"
echo "Checks passed: HTTPS and HTTP/2 work, and untrusted certificates are refused"
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install:"
cat <<EOT
  pushd $TOP/$PKG
  sudo make install
  rm -rf docs/examples/.deps
  find docs \\( -name Makefile\\* -o -name \\*.1 -o -name \\*.3 -o -name CMakeLists.txt \\) -delete
  sudo cp -v -R docs -T /usr/share/doc/$PKG
  popd
EOT
