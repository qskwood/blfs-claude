#!/bin/bash
# Installs the BLFS shell startup files. Run with sudo.
# https://www.linuxfromscratch.org/blfs/view/systemd/postlfs/profile.html
# Files it replaces are kept with the ending .before-blfs
# A folder name as argument installs there instead, to try it out.
set -euo pipefail
cd "$(dirname "$0")"
DEST=${1:-}
install -v -dm755 "$DEST"/etc/profile.d "$DEST"/etc/skel
for f in etc/profile etc/bashrc etc/profile.d/{extrapaths,readline,umask,i18n}.sh; do
  bash -n "$f"
  if [ -e "$DEST/$f" ] && ! cmp -s "$f" "$DEST/$f" && [ ! -e "$DEST/$f.before-blfs" ]; then
    cp -pv "$DEST/$f" "$DEST/$f.before-blfs"
  fi
  install -v -m644 "$f" "$DEST/$f"
done
install -v -m600 etc/skel/.bash* "$DEST"/etc/skel/
[ -e "$DEST/etc/dircolors" ] || dircolors -p > "$DEST/etc/dircolors"
chmod 644 "$DEST/etc/dircolors"
echo "Startup files installed"
