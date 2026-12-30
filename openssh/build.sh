#!/bin/bash
# openssh 10.7p1 with PAM
# https://www.linuxfromscratch.org/blfs/view/systemd/postlfs/openssh.html
# This release calls itself 10.7p2; the p1 and p2 tarballs are identical.
# Run as lfs. Builds, tests and lists the files; the real install is manual.
set -eo pipefail
[ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
PKG=openssh-10.7p1
TARBALL=$PKG.tar.gz
URL=https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/$TARBALL
SHA256=16f91007ae0b9730bafaa2d5f2ecf085e03e815d2c4283c325b4bfbb20d12460
TOP=${TOP:-/sources/blfs}
KEEP=${KEEP:-/sources/blfs/keep/openssh}
GROUPS_N=6                    # groups of tests to run at the same time

pkgconf --exists pam || { echo "Install Linux-PAM first"; exit 1; }
mkdir -p "$KEEP"
cd "$TOP"
[ -e "$TARBALL" ] || wget "$URL"
echo "$SHA256  $TARBALL" | sha256sum -c
rm -rf "$PKG"
tar -xf "$TARBALL"
cd "$PKG"

./configure --prefix=/usr                            \
            --sysconfdir=/etc/ssh                    \
            --with-privsep-path=/var/lib/sshd        \
            --with-default-path=/usr/bin             \
            --with-superuser-path=/usr/sbin:/usr/bin \
            --with-pid-dir=/run                      \
            --with-pam
make -j"$(nproc)"
make -j"$(nproc)" regress-prep regress-binaries regress-unit-binaries

STAGE=$(mktemp -d)
SSHD_PID=
trap '[ -z "$SSHD_PID" ] || kill $SSHD_PID; rm -rf "$STAGE"' EXIT

# The book runs "make -j1 tests", which takes about 11 minutes, mostly waiting.
# Run the same tests in groups, each with its own copy of the build and its own
# port. Within a group they still run one at a time.
echo "Running OpenSSH's tests in $GROUPS_N groups (about 10 minutes, no output)..."
rm -f "$KEEP"/test-*.log
LTESTS=$(make -s -C regress --eval='list-ltests: ; @echo $(LTESTS)' list-ltests | tail -1)
[ "$(wc -w <<< "$LTESTS")" -gt 90 ] || { echo "Could not list the tests"; exit 1; }
# The build records its own folder; make each copy use itself instead, keeping
# the file times so that nothing is rebuilt
own_paths() {
  local f
  for f in $(grep -rlIF --include=Makefile --include='*.sh' --include='*.status' "$PWD" "$1"); do
    touch -r "$f" "$STAGE/time"
    sed -i "s#$PWD#$1#g" "$f"
    touch -r "$STAGE/time" "$f"
  done
}
PIDS=
for g in $(seq "$GROUPS_N"); do
  cp -a . "$STAGE/t$g"
  own_paths "$STAGE/t$g"
  LIST=$(tr ' ' '\n' <<< "$LTESTS" | awk -v n="$GROUPS_N" -v g="$g" 'NF && NR%n==g%n' | xargs)
  make -C "$STAGE/t$g" -j1 t-exec LTESTS="$LIST" TEST_SSH_PORT=$((4200 + g*100)) \
    < /dev/null &> "$KEEP/test-$g.log" &
  PIDS="$PIDS $!"
done
cp -a . "$STAGE/t0"
own_paths "$STAGE/t0"
make -C "$STAGE/t0" -j1 file-tests interop-tests extra-tests unit < /dev/null &> "$KEEP/test-0.log" &
PIDS="$PIDS $!"
BAD=
for p in $PIDS; do wait "$p" || BAD=1; done
[ -z "$BAD" ] || { echo "TESTS FAILED:"; grep -aE '^(failed|FATAL)|\*\*\*' "$KEEP"/test-*.log; exit 1; }
RAN=$(cat "$KEEP"/test-[1-9].log | grep -ac '^run test ')
[ "$RAN" = "$(wc -w <<< "$LTESTS")" ] || { echo "Only $RAN connection tests ran"; exit 1; }
grep -aq 'unit tests passed' "$KEEP/test-0.log"
grep -aq 'all file-tests passed' "$KEEP/test-0.log"
echo "All tests passed: $RAN connection tests, plus the file and unit tests"
rm -rf "$STAGE"/t? "$STAGE/time"

# Trial install into a temporary folder, for the file list and the checks below
make DESTDIR="$STAGE" install > /dev/null 2>&1
install -m755    contrib/ssh-copy-id "$STAGE/usr/bin"
install -m644    contrib/ssh-copy-id.1 "$STAGE/usr/share/man/man1"
install -m755 -d "$STAGE/usr/share/doc/$PKG"
install -m644    INSTALL LICENCE OVERVIEW README* "$STAGE/usr/share/doc/$PKG"
(cd "$STAGE" && find . ! -type d | sed 's/^\.//' | sort) > "$KEEP/installed-files.txt"

ldd "$STAGE/usr/libexec/sshd-session" | grep libpam > /dev/null || { echo "Built without PAM: do not install"; exit 1; }

# Start a private copy of the new server with your own sshd_config, and log in
S=$STAGE/ssh PORT=22022 L=$STAGE/usr/libexec
mkdir "$S"
ssh-keygen -q -t ed25519 -N '' -f "$S/host"
ssh-keygen -q -t rsa -b 2048 -N '' -f "$S/user"            # RSA, like your own key
{ cat "$S/user.pub"; cat ~/.ssh/authorized_keys; } > "$S/keys"
sed "s#/usr/libexec/#$L/#" /etc/ssh/sshd_config > "$S/config"
SSHD_OPTS=(-f "$S/config" -h "$S/host" -p $PORT -o ListenAddress=127.0.0.1
  -o AuthorizedKeysFile="$S/keys" -o StrictModes=no -o PidFile=none
  -o SshdSessionPath="$L/sshd-session" -o SshdAuthPath="$L/sshd-auth")
"$STAGE/usr/sbin/sshd" -t "${SSHD_OPTS[@]}"
"$STAGE/usr/sbin/sshd" -D -e "${SSHD_OPTS[@]}" 2> "$S/log" &
SSHD_PID=$!
sleep 1
C=(-F /dev/null -i "$S/user" -o BatchMode=yes -o StrictHostKeyChecking=no
   -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
fail() { cat "$S/log"; echo "$1: do not install"; exit 1; }
for c in /usr/bin/ssh "$STAGE/usr/bin/ssh"; do             # current and new client
  [ "$($c "${C[@]}" -p $PORT "$(id -un)@127.0.0.1" echo ssh-works)" = ssh-works ] || fail "Login failed with $c"
done
"$STAGE/usr/bin/scp" -S "$STAGE/usr/bin/ssh" "${C[@]}" -P $PORT "$TOP/$PKG/README" \
  "$(id -un)@127.0.0.1:$S/copied" || fail "scp failed"
cmp "$TOP/$PKG/README" "$S/copied"
grep -q 'Accepted publickey' "$S/log"
if [ -n "$HOLD" ]; then echo "HOLDING $PORT"; sleep "$HOLD"; fi
echo "Compatibility checks passed: your sshd_config, login and file copy"

echo
echo "$PKG is built. $(wc -l < "$KEEP/installed-files.txt") files listed in $KEEP/installed-files.txt"
echo "To install (your settings and host keys in /etc/ssh are kept):"
cat <<EOF
  pushd $TOP/$PKG
  sudo make install
  sudo install -v -m755    contrib/ssh-copy-id /usr/bin
  sudo install -v -m644    contrib/ssh-copy-id.1 /usr/share/man/man1
  sudo install -v -m755 -d /usr/share/doc/$PKG
  sudo install -v -m644    INSTALL LICENCE OVERVIEW README* /usr/share/doc/$PKG
  popd
  grep -q '^UsePAM' /etc/ssh/sshd_config || echo 'UsePAM yes' | sudo tee -a /etc/ssh/sshd_config
  sudo sshd -t && sudo systemctl restart sshd
Keep this SSH session open, and check that a NEW one works before you reboot.
EOF
