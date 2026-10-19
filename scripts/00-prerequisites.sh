#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
case ${1:-} in
    --help) usage '[--plan]'; exit 0 ;;
    --plan|'') ;;
    *) die "Unknown option: $1" ;;
esac
[[ $# -le 1 ]] || die "Too many arguments"
if [[ ${1:-} == --plan ]]; then
    printf 'Debian 13 trixie-backports: main non-free-firmware\n'
    printf 'Latest backports: linux-image-amd64 linux-headers-amd64; minimum %s\n' "$MIN_KERNEL"
    printf 'Audited reference: %s (%s)\n' "$REFERENCE_KERNEL" "$DEBIAN_VERSION"
    printf 'Backports firmware: firmware-iwlwifi firmware-intel-graphics firmware-misc-nonfree\n'
    printf 'Debian SOF firmware, build dependencies, DKMS, mokutil; no camera build/install.\n'
    exit 0
fi
require_root
source /etc/os-release
[[ $ID == debian && $VERSION_ID == 13 ]] || die "Expected Debian 13"
[[ $(dpkg --print-architecture) == amd64 ]] || die "Expected Debian amd64"
[[ $(cat /sys/class/dmi/id/product_name) == "Dell Pro 16 Plus PB16250" ]] ||
    die "This recipe is restricted to Dell Pro 16 Plus PB16250"
file=/etc/apt/sources.list.d/debian-backports.sources
content='Types: deb deb-src
URIs: http://deb.debian.org/debian
Suites: trixie-backports
Components: main non-free-firmware
Enabled: yes
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg'
if [[ -e $file ]]; then
    [[ $(cat "$file") == "$content" ]] || die "Review the existing $file before proceeding"
else
    printf '%s\n' "$content" > "$file"
fi
apt-get update
apt-get install build-essential dkms initramfs-tools git curl patch kmod \
    autoconf automake libtool pkg-config cmake ninja-build \
    libexpat1-dev libdrm-dev libssl-dev libgstreamer1.0-dev \
    libgstreamer-plugins-base1.0-dev gstreamer1.0-tools \
    gstreamer1.0-plugins-base gstreamer1.0-plugins-good v4l-utils mokutil \
    firmware-sof-signed xdg-desktop-portal
apt-get install -t trixie-backports \
    linux-image-amd64 linux-headers-amd64 \
    firmware-iwlwifi firmware-intel-graphics firmware-misc-nonfree \
    pipewire pipewire-pulse wireplumber gstreamer1.0-pipewire \
    libpipewire-0.3-dev libspa-0.2-dev
printf 'Save work, reboot into the new backports kernel (minimum %s), then continue with step 01.\n' "$MIN_KERNEL"
printf 'Reference source is %s; newer kernels attempt builds but are not guaranteed compatible.\n' "$REFERENCE_KERNEL"
