#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
[[ ${1:-} != --help ]] || { usage ''; exit 0; }
[[ $# == 0 ]] || die "Unexpected arguments"
require_kernel
require_stock_usbio
set_release
/usr/sbin/dkms status -k "$KERNEL"
for name in "${MODULES[@]}"; do
    status=$(/usr/sbin/dkms status -m "$name" -v "$VERSION" -k "$KERNEL")
    [[ $status == *": installed"* ]] || die "$name/$VERSION is not installed"
done
for module in ipu_bridge intel_cvs ov05c10; do
    [[ -d /sys/module/$module ]] || die "Module not loaded: $module"
    disk=$(/usr/sbin/modinfo -F srcversion "$module")
    [[ -n $disk && -r /sys/module/$module/srcversion ]] ||
        die "Cannot compare loaded and installed $module"
    [[ $(cat "/sys/module/$module/srcversion") == "$disk" ]] ||
        die "$module loaded source differs from disk; fully power-cycle first"
    /usr/sbin/modinfo -F filename "$module"
done
path=$(/usr/sbin/modinfo -F filename intel_skl_int3472_discrete)
[[ $path == /lib/modules/$KERNEL/kernel/* || $path == /usr/lib/modules/$KERNEL/kernel/* ]] ||
    die "INT3472 is not the stock kernel module: $path"
printf '%s\n' "$path"
for module in usbio gpio_usbio i2c_usbio; do
    [[ -d /sys/module/$module && -r /sys/module/$module/taint ]] ||
        die "Debian USBIO module is not loaded: $module"
    if grep -q O "/sys/module/$module/taint"; then
        die "Out-of-tree $module is still loaded; fully power-cycle to test Debian USBIO"
    fi
    /usr/sbin/modinfo -F filename "$module"
done
graph=$(media-ctl -d /dev/media0 -p)
[[ $graph == *"Intel CVS"* && $graph == *"ov05c10"* ]] ||
    die "Sensor/CVS media graph is incomplete"
printf '%s\n' "$graph"
env -u LD_LIBRARY_PATH ldd /usr/lib/gstreamer-1.0/libgsticamerasrc.so
journalctl -k -b --no-pager -g 'intel_cvs|ov05c10|usbio' -n 100
printf 'Graph/module checks passed. Still check picture, frame rate, LED and repeated start/stop.\n'
