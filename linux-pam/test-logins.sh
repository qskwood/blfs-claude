#!/bin/bash
# Try real logins against the new PAM, shadow, sudo, OpenSSH and systemd, in a
# private copy of the system. Nothing on the real system is changed.
# Run as lfs, after all five are built and before installing the last four.
set -eEo pipefail
trap 'echo "test-logins: stopped at line $LINENO: do not install"' ERR
HERE=$(cd "$(dirname "$0")" && pwd)
export HERE TOP=${TOP:-/sources/blfs}
OWN=(unshare --user --map-root-user --map-auto)
if [ -z "$INSIDE" ]; then
  [ "$(id -u)" != 0 ] || { echo "Run this as lfs, not root"; exit 1; }
  ROOT=$(mktemp -d /var/tmp/logins.XXXXXX)
  export ROOT
  trap '"${OWN[@]}" rm -rf --one-file-system "$ROOT"' EXIT       # the files belong to several users
  INSIDE=1 "${OWN[@]}" --mount --pid --fork --kill-child bash "$HERE/test-logins.sh"
  exit
fi

# /usr is a copy made of links, which the new programs then replace
echo "Preparing a private copy of the system..."
chmod 755 "$ROOT"
mkdir -p "$ROOT"/{host,proc,dev,run,tmp,root,home,var/{log,mail,tmp,lib/sshd}}
mount --rbind / "$ROOT/host"
cp -as "$ROOT/host/usr" "$ROOT/usr"
for d in bin sbin lib; do ln -s usr/$d "$ROOT/$d"; done
cp -a /lib64 "$ROOT/lib64"
cp -a /etc "$ROOT/etc" 2> /dev/null || true         # all but the private files
chown -R 0:0 "$ROOT/etc"
ln -s / "$ROOT$ROOT"                                # so the links work inside too

echo "Installing the new programs into it..."
L=$ROOT/tmp/install.log
# Take away the links to files about to be replaced: installing through a link
# would try to write to the real file
LISTS=$(printf "$(dirname "$HERE")/%s/installed-files.txt " linux-pam shadow systemd sudo openssh)
cat $LISTS | grep -v '^/etc/' | while read -r f; do
  if [ -L "$ROOT$f" ]; then rm "$ROOT$f"; fi
done
set +e                                 # so that the ( ) stops at its first error
(
  set -e
  DESTDIR=$ROOT meson install --no-rebuild -C "$TOP/Linux-PAM-1.7.4/build"
  chmod 4755 "$ROOT/usr/sbin/unix_chkpwd"
  make -C "$TOP/shadow-4.20.5" exec_prefix=/usr pamddir= DESTDIR="$ROOT" install
  DESTDIR=$ROOT meson install --no-rebuild -C "$TOP/systemd-261.6/build"
  make -C "$TOP/sudo-1.9.17p2" DESTDIR="$ROOT" install
  make -C "$TOP/openssh-10.7p1" DESTDIR="$ROOT" install-nokeys
  install -m755 "$TOP/openssh-10.7p1/contrib/ssh-copy-id" "$ROOT/usr/bin/"
  cp /etc/login.defs "$ROOT/etc/login.defs"          # your own settings
  DESTDIR=$ROOT bash "$HERE/install-config.sh"
) > "$L" 2>&1
RC=$?
set -e
[ $RC = 0 ] || { tail -20 "$L"; echo "Could not install into the copy: do not install"; exit 1; }
cat $LISTS | grep -vE '^/(etc|usr/share)/' | while read -r f; do
  [ -e "$ROOT$f" ] || [ -L "$ROOT$f" ] || { echo "$f was not installed: do not install"; exit 1; }
done

# Test accounts. "tester" is in wheel, "guest" is not
cat > "$ROOT/etc/passwd" <<'E'
root:x:0:0:root:/root:/bin/bash
sshd:x:50:50:sshd PrivSep:/var/lib/sshd:/bin/false
tester:x:1000:1000::/home/tester:/bin/bash
guest:x:1001:1001::/home/guest:/bin/bash
nobody:x:65534:65534::/dev/null:/usr/bin/false
E
printf '%s\n' root:x:0: tty:x:5: utmp:x:13: sshd:x:50: wheel:x:97:tester tester:x:1000: guest:x:1001: nogroup:x:65534: > "$ROOT/etc/group"
printf '%s:!:20000:0:99999:7:::\n' root sshd tester guest nobody > "$ROOT/etc/shadow"
rm -f "$ROOT"/etc/{sub{u,g}id,gshadow}{,-}
touch "$ROOT"/etc/{subuid,subgid} "$ROOT/var/log/lastlog"
chmod 600 "$ROOT/etc/shadow"
printf 'passwd: files\ngroup: files\nshadow: files\nhosts: files\n' > "$ROOT/etc/nsswitch.conf"
rm -rf "$ROOT/etc/sudoers.d"; mkdir -m 750 "$ROOT/etc/sudoers.d"
cp "$(dirname "$HERE")/sudo/00-sudo" "$ROOT/etc/sudoers.d/"
install -d -o 1000 -g 1000 -m700 "$ROOT/home/tester" "$ROOT/home/tester/.ssh"
install -d -o 1001 -g 1001 -m700 "$ROOT/home/guest"
chmod 700 "$ROOT/root" "$ROOT/var/lib/sshd"; chmod 1777 "$ROOT/tmp"
sed -i '/^Include/d; /^UsePAM/d' "$ROOT/etc/ssh/sshd_config"
echo 'UsePAM yes' >> "$ROOT/etc/ssh/sshd_config"
rm -f "$ROOT"/etc/ssh/ssh_host_*
cp "$HERE/logins.py" "$ROOT/tmp/"
mount -t tmpfs -o mode=755 tmpfs "$ROOT/dev"          # its own terminals
mkdir "$ROOT/dev/pts" "$ROOT/dev/shm"
mount -t devpts -o newinstance,ptmxmode=666,gid=5,mode=620 devpts "$ROOT/dev/pts"
ln -s pts/ptmx "$ROOT/dev/ptmx"
for d in null zero full random urandom tty; do
  touch "$ROOT/dev/$d"
  mount --bind /dev/$d "$ROOT/dev/$d"
done
ln -s /proc/self/fd "$ROOT/dev/fd"
mount -t proc proc "$ROOT/proc"
mount -t tmpfs tmpfs "$ROOT/run"
echo "Trying logins..."
env -i PATH=/usr/bin:/usr/sbin TERM=dumb HOME=/root LANG=C.UTF-8 KEEP_LOG="$KEEP_LOG" \
  chroot "$ROOT" /usr/bin/python3 -I /tmp/logins.py
