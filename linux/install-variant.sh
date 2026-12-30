#!/bin/bash
# Installs a kernel built with its own "Local version" (for example 7.3.11-userns)
# next to the existing ones, and makes it the default in GRUB. Run with sudo.
# Replaces nothing: every current kernel stays in the boot menu.
#   install-variant.sh --dry-run    shows the new grub.cfg and changes nothing
set -euo pipefail
export PATH=/usr/sbin:/usr/bin
SRC=${SRC:-/sources/blfs/linux-7.3.11}
CFG=${GRUBCFG:-/boot/grub/grub.cfg}
SUF=lfs-13.1-systemd
stop() { echo "$*; nothing installed"; exit 1; }
NEW=$(mktemp)
trap 'rm -f "$NEW"' EXIT

cd "$SRC"
REL=$(cat include/config/kernel.release)
[ -s arch/x86/boot/bzImage ] && [ -s System.map ] && [ -s modules.order ] || stop "the kernel is not built"
[ "$(sed -n 's/^#define UTS_RELEASE "\(.*\)"/\1/p' include/generated/utsrelease.h)" = "$REL" ] || stop "the build is not complete"
[ ! .config -nt include/config/auto.conf ] || stop ".config changed after the last build, so run make again"
grep -qaF "$REL (" arch/x86/boot/bzImage || stop "the kernel image is not $REL, so run make again"
[ ! -e "/boot/vmlinuz-$REL-$SUF" ] && [ ! -e "/usr/lib/modules/$REL" ] || stop "$REL is already installed"

# The new grub.cfg: a copy of the first entry, for the new kernel, placed first
OLD=$(sed -n "s#.*/boot/vmlinuz-\(.*\)-$SUF .*#\1#p" "$CFG" | head -1)
[ -n "$OLD" ] && [ -s "/boot/vmlinuz-$OLD-$SUF" ] || stop "could not read the current default from $CFG"
grep -qF "vmlinuz-$REL-$SUF" "$CFG" && stop "$REL is already in $CFG"
awk -v old="$OLD-$SUF" -v new="$REL-$SUF" '
  function swap(s,  i,o) { o=""; while (i=index(s,old)) { o=o substr(s,1,i-1) new; s=substr(s,i+length(old)) } return o s }
  /^menuentry/ && !seen { seen=1; inside=1 }
  inside { e=e $0 "\n"; if ($0 ~ /^}/) { inside=0; printf "%s\n%s", swap(e), e } ; next }
  { print }' "$CFG" > "$NEW"
grub-script-check "$NEW"
[ "$(grep -c '^menuentry' "$NEW")" = $(( $(grep -c '^menuentry' "$CFG") + 1 )) ] || stop "the new GRUB menu looks wrong"
[ "$(grep -c "vmlinuz-$REL-$SUF" "$NEW")" = 1 ] || stop "the new GRUB menu looks wrong"
# Every line of the current menu must still be there
[ -z "$(diff "$CFG" "$NEW" | grep '^<' || true)" ] || stop "the new GRUB menu looks wrong"
if [ "${1:-}" = --dry-run ]; then cat "$NEW"; exit 0; fi

[ "$(id -u)" = 0 ] || stop "run this with sudo"
make modules_install
[ -s "/usr/lib/modules/$REL/modules.dep" ]
cp -v arch/x86/boot/bzImage "/boot/vmlinuz-$REL-$SUF"
cp -v System.map "/boot/System.map-$REL"
cp -v .config "/boot/config-$REL"
cmp arch/x86/boot/bzImage "/boot/vmlinuz-$REL-$SUF"
cp -v "$CFG" "$CFG.before-$REL"
# Everything the new entry needs is in place, so switch GRUB last
cp "$NEW" "$CFG.new"
chmod 644 "$CFG.new"
sync
mv "$CFG.new" "$CFG"
sync
echo
echo "INSTALLED: Linux $REL is now the default. $OLD is the second menu entry."
echo "Reboot when ready."
