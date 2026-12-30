#!/bin/bash
# Install the PAM settings for logins, su, sudo, SSH and the account tools.
# https://www.linuxfromscratch.org/blfs/view/systemd/postlfs/{linux-pam,shadow}.html
# Run with sudo. DESTDIR=folder installs into a copy of the system instead.
set -eEo pipefail
trap 'echo "install-config: stopped at line $LINENO"' ERR
[ "$(id -u)" = 0 ] || { echo "Run this with sudo"; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)
ETC=${DESTDIR%/}/etc
[ -e "${DESTDIR%/}/usr/lib/security/pam_unix.so" ] || { echo "Install Linux-PAM first"; exit 1; }

install -d -m755 "$ETC/pam.d" "$ETC/systemd/logind.conf.d"
install -v -m644 "$HERE"/etc/pam.d/* "$ETC/pam.d/"
install -v -m644 "$HERE"/etc/systemd/logind.conf.d/* "$ETC/systemd/logind.conf.d/"

# PAM does these jobs now, so shadow must not do them too (the original is kept)
[ -e "$ETC/login.defs.orig" ] || cp -pv "$ETC/login.defs" "$ETC/login.defs.orig"
for F in FAIL_DELAY FAILLOG_ENAB LASTLOG_ENAB MAIL_CHECK_ENAB OBSCURE_CHECKS_ENAB \
         PORTTIME_CHECKS_ENAB QUOTAS_ENAB CONSOLE MOTD_FILE FTMP_FILE NOLOGINS_FILE \
         ENV_HZ PASS_MIN_LEN SU_WHEEL_ONLY PASS_CHANGE_TRIES PASS_ALWAYS_WARN \
         CHFN_AUTH ENCRYPT_METHOD ENVIRON_FILE; do
  sed -i "s/^$F\b/# &/" "$ETC/login.defs"
done
for f in login.access limits; do
  [ ! -f "$ETC/$f" ] || mv -v "$ETC/$f" "$ETC/$f.NOUSE"
done
echo "PAM settings installed"
