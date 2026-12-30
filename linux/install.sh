#!/bin/bash
# Installs the already-built Linux 7.3.11 next to 7.1.8. Run as root.
# Deletes nothing. 7.1.8 stays as the second GRUB entry.
set -euo pipefail
export PATH=/usr/sbin:/usr/bin
V=7.3.11
SRC=/sources/blfs/linux-$V
CFG=${GRUBCFG:-/boot/grub/grub.cfg}
NEW=$(mktemp)
trap 'rm -f "$NEW"' EXIT

# Build the new grub.cfg: a copy of the 7.1.8 entry, for 7.3.11, placed first
grep -q "vmlinuz-$V" "$CFG" && { echo "$V is already in $CFG; nothing done"; exit 1; }
awk -v v="$V" '
  /^menuentry/ && !done {inside=1}
  {line[++n]=$0}
  inside {e=e $0 "\n"; if ($0 ~ /^}/) {inside=0; done=1; first=n}}
  END {
    new=e; gsub(/7\.1\.8/, v, new)
    cnt=split(e, tmp, "\n")-1
    for (i=1;i<=n;i++) { if (i==first-cnt+1) printf "%s\n", new; print line[i] }
  }' "$CFG" > "$NEW"
grub-script-check "$NEW"
[ "$(grep -c '^menuentry' "$NEW")" = 2 ]
[ "$(grep -c "vmlinuz-$V-lfs" "$NEW")" = 1 ]
[ "$(grep -c "vmlinuz-7.1.8-lfs" "$NEW")" = 1 ]
if [ "${1:-}" = --dry-run ]; then cat "$NEW"; exit 0; fi

[ "$(id -u)" = 0 ] || { echo "run this as root"; exit 1; }
[ "$(cat /sources/blfs/keep/linux/rc)" = 0 ] || { echo "the build did not succeed"; exit 1; }
[ -s /boot/vmlinuz-7.1.8-lfs-13.1-systemd ]
cd "$SRC"
make modules_install
[ -s /lib/modules/$V/modules.dep ]
cp -v arch/x86/boot/bzImage /boot/vmlinuz-$V-lfs-13.1-systemd
cp -v System.map /boot/System.map-$V
cp -v .config /boot/config-$V
cmp arch/x86/boot/bzImage /boot/vmlinuz-$V-lfs-13.1-systemd
cp -v "$CFG" "$CFG.7.1.8-only"
# Everything the new entry needs is in place, so switch GRUB last
cp "$NEW" "$CFG.new"; chmod 644 "$CFG.new"; sync; mv "$CFG.new" "$CFG"; sync
echo
echo "INSTALLED: Linux $V is now the default, 7.1.8 is the second menu entry."
echo "Reboot when ready."
