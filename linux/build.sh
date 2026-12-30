#!/bin/bash
# Builds Linux 7.3.11 as user lfs. Installs nothing.
exec > /sources/blfs/keep/linux/build.log 2>&1
cd /sources/blfs || exit 1
rc=1; trap 'echo "BUILD EXIT rc=$rc $(date -u +%FT%TZ)"; echo $rc > /sources/blfs/keep/linux/rc' EXIT
echo "START $(date -u +%FT%TZ)"
set -o pipefail
ON="PSI CGROUPS MEMCG CGROUP_SCHED RELOCATABLE RANDOMIZE_BASE STACKPROTECTOR STACKPROTECTOR_STRONG NET INET IPV6 DEVTMPFS DEVTMPFS_MOUNT DMIID SYSFB_SIMPLEFB TTY DRM DRM_PANIC DRM_FBDEV_EMULATION DRM_SIMPLEDRM FRAMEBUFFER_CONSOLE INOTIFY_USER TMPFS TMPFS_POSIX_ACL PCI PCI_MSI IOMMU_SUPPORT IRQ_REMAP X86_X2APIC EFI EFI_STUB BLOCK EFI_PARTITION VFAT_FS EFIVAR_FS NLS NLS_CODEPAGE_437 NLS_ISO8859_1 EXT4_FS SWAP ATA SATA_AHCI ATA_PIIX BLK_DEV_SD E1000 HYPERVISOR_GUEST PARAVIRT"
OFF="WERROR PSI_DEFAULT_DISABLED IKHEADERS RT_GROUP_SCHED EXPERT UEVENT_HELPER FW_LOADER_USER_HELPER LEGACY_TIOCSTI"
tar -xf linux-7.3.11.tar.xz && cd linux-7.3.11 && cp /boot/config-7.1.8 .config && make olddefconfig || exit 1
bad=
for o in $ON; do grep -q "^CONFIG_$o=y" .config || bad="$bad $o"; done
for o in $OFF; do ! grep -q "^CONFIG_$o=[ym]" .config || bad="$bad !$o"; done
grep -q '^CONFIG_DRM_VMWGFX=m' .config || bad="$bad VMWGFX"
[ -z "$bad" ] || { echo "CONFIG MISMATCH:$bad"; exit 1; }
echo "config verified"
make -j4 && [ "$(make -s kernelrelease)" = 7.3.11 ] && [ -s arch/x86/boot/bzImage ] && rc=0
