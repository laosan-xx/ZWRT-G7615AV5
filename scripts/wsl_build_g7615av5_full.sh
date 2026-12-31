#!/usr/bin/env bash
# Build ZWRT for ZTE ZXHN G7615AV5 from source: Full edition (FTTR master, no iStore).
# Same recipe as the "Build Stage 2" step of .github/workflows/build-zwrt-g7615av5.yml.
# Only sysupgrade.bin is built; Stage 1 flashing uses the compact transit initramfs.itb.
#
# Usage (PowerShell, in the folder where you cloned this repo):
#   wsl -u root -- bash scripts/wsl_build_g7615av5_full.sh
# Root is only used to apt-install build dependencies; compiling runs as your normal WSL user.
# Results go to firmware/. Options (ZWRT_SRC, BUILD_DIR, ...): see wsl_build_common.sh.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/wsl_build_common.sh"

build_full() {
  cd "$BUILD_DIR"

  zwrt_patch_tree

  echo "[*] Staging custom rootfs overlay (files/ + files-full/: tuning, FTTR master on by default)"
  zwrt_stage_overlay files files-full

  echo "[*] Adding extension feeds (third-party apps, passwall)"
  zwrt_add_extra_feeds
  echo "[*] Updating & installing feeds"
  ./scripts/feeds update -a
  zwrt_drop_feed_passwall
  ./scripts/feeds update -i luci
  # Links of an older run would shadow the packages that moved into the core tree
  rm -rf package/feeds
  ./scripts/feeds install -a

  echo "[*] Cloning custom packages (sanlink, Nikki, Vantage)"
  zwrt_clone_custom_packages
  echo "[*] Applying custom defaults"
  zwrt_apply_settings

  echo "[*] Configuring zte_g7615av5 Full (no iStore, 1 MiB SquashFS block size)"
  cat > .config <<'EOF'
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615av5=y
# Transit initramfs.itb is built separately by wsl_build_g7615av5.sh
# CONFIG_TARGET_ROOTFS_INITRAMFS is not set
CONFIG_TARGET_SQUASHFS_BLOCK_SIZE=1024
CONFIG_DEVEL=y
CONFIG_CCACHE=y

# Storage/NAS LuCI apps (no iStore; Vantage is the only theme)
CONFIG_PACKAGE_luci-app-diskman=y
CONFIG_PACKAGE_luci-i18n-diskman-zh-cn=y
CONFIG_PACKAGE_luci-app-filetransfer=y
CONFIG_PACKAGE_luci-i18n-filetransfer-zh-cn=y
CONFIG_PACKAGE_luci-compat=y
CONFIG_PACKAGE_luci-lib-ipkg=y
CONFIG_PACKAGE_luci-ssl-openssl=y

# ZWRT built-in, router & utility LuCI apps
CONFIG_PACKAGE_luci-app-zte-iptv=y
CONFIG_PACKAGE_luci-i18n-zte-iptv-zh-cn=y
CONFIG_PACKAGE_luci-app-ttyd=y
CONFIG_PACKAGE_luci-i18n-ttyd-zh-cn=y
CONFIG_PACKAGE_luci-app-upnp=y
CONFIG_PACKAGE_luci-i18n-upnp-zh-cn=y
CONFIG_PACKAGE_luci-app-wol=y
CONFIG_PACKAGE_luci-i18n-wol-zh-cn=y
CONFIG_PACKAGE_luci-app-usteer=y
CONFIG_PACKAGE_luci-i18n-usteer-zh-cn=y
CONFIG_PACKAGE_luci-app-zte-audit=y
# Disabled on ZX279133: manual CPU frequency overrides can trigger bootloops (see #8)
# CONFIG_PACKAGE_cpufreq is not set
# CONFIG_PACKAGE_luci-app-cpufreq is not set
# CONFIG_PACKAGE_luci-i18n-cpufreq-zh-cn is not set
CONFIG_PACKAGE_luci-app-ramfree=y
CONFIG_PACKAGE_luci-i18n-ramfree-zh-cn=y
CONFIG_PACKAGE_luci-app-vlmcsd=y
CONFIG_PACKAGE_luci-i18n-vlmcsd-zh-cn=y
CONFIG_PACKAGE_vlmcsd=y

# Memory & diagnostics
CONFIG_PACKAGE_zram-swap=y
CONFIG_PACKAGE_kmod-zram=y
CONFIG_PACKAGE_kmod-inet-diag=y
CONFIG_PACKAGE_kmod-tcp-bbr=y
CONFIG_PACKAGE_ucode-mod-socket=y
CONFIG_PACKAGE_ss=y

# USB storage & filesystems (G7615AV5 has dual USB)
CONFIG_PACKAGE_kmod-usb-storage=y
CONFIG_PACKAGE_kmod-usb-storage-extras=y
CONFIG_PACKAGE_kmod-usb-storage-uas=y
CONFIG_PACKAGE_kmod-fs-ext4=y
CONFIG_PACKAGE_kmod-fs-exfat=y
CONFIG_PACKAGE_kmod-fs-ntfs3=y
CONFIG_PACKAGE_kmod-fs-vfat=y
CONFIG_PACKAGE_ntfs3-mount=y
CONFIG_PACKAGE_automount=y

# USB tethering and CDC network adapters
CONFIG_PACKAGE_kmod-usb-net=y
CONFIG_PACKAGE_kmod-usb-net-cdc-ether=y
CONFIG_PACKAGE_kmod-usb-net-cdc-ncm=y
CONFIG_PACKAGE_kmod-usb-net-rndis=y
CONFIG_PACKAGE_kmod-usb-wdm=y

# CLI utilities
CONFIG_PACKAGE_bash=y
CONFIG_PACKAGE_unzip=y
CONFIG_PACKAGE_coreutils-timeout=y
CONFIG_PACKAGE_curl=y
CONFIG_PACKAGE_mtr-nojson=y
CONFIG_PACKAGE_tcping=y
CONFIG_PACKAGE_screen=y
CONFIG_PACKAGE_htop=y
CONFIG_PACKAGE_iperf3=y
CONFIG_PACKAGE_openssh-sftp-server=y
CONFIG_PACKAGE_nano=y
CONFIG_PACKAGE_lsblk=y
CONFIG_PACKAGE_blkid=y
EOF
  zwrt_append_custom_config
  zwrt_make_image
}

collect_full() {
  zwrt_collect . '*g7615av5*squashfs-sysupgrade.bin' zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin
  zwrt_collect . '*g7615av5*.manifest'               zwrt-zte-zx279133-zte_g7615av5.manifest
  zwrt_finish_collect .
}

zwrt_main build_g7615av5_full.log build_full collect_full
