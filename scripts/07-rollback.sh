#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
[[ ${1:-} != --help ]] || { usage '/var/backups/pb16250-camera-TIMESTAMP-PID'; exit 0; }
[[ $# == 1 ]] || die "Specify the backup directory printed by step 04"
require_root
require_kernel
backup=$(realpath "$1")
[[ $backup == /var/backups/pb16250-camera-* ]] || die "Not a camera backup directory"
for file in kernel version dkms-before.txt installed-files.list0 previous-files.list0 userspace-before.tar.gz; do
    [[ -f $backup/$file ]] || die "Incomplete backup: $file"
done
[[ $(cat "$backup/kernel") == "$KERNEL" ]] || die "Backup is for another kernel"
version=$(cat "$backup/version")
[[ $version =~ ^7[.][0-9]+[.][0-9]+[+]pb16250[.][0-9a-f]{12}$ ]] || die "Invalid backup version"
if systemctl list-units --state=active --no-legend 'camera-pipewire@*.service' | grep -q . ||
    systemctl is-active --quiet camera-loopback.service; then
    die "Stop all camera services before rollback"
fi
for name in "${MODULES[@]}"; do
    override="/etc/dkms/$name-$version.conf"
    if [[ -e $override || -L $override ]]; then
        if [[ -L $override ]] || ! cmp -s "$ROOT/config/dkms-vision-disabled.conf" "$override"; then
            die "Review existing release-specific DKMS override before rollback: $override"
        fi
    fi
done
for name in "${MODULES[@]}"; do
    status=$(/usr/sbin/dkms status -m "$name" -v "$version" -k "$KERNEL")
    if [[ $status == *": installed"* ]]; then
        /usr/sbin/dkms uninstall -m "$name" -v "$version" -k "$KERNEL"
    fi
    override="/etc/dkms/$name-$version.conf"
    install -m 0644 "$ROOT/config/dkms-vision-disabled.conf" "$override"
done
if [[ -d $backup/dkms-overrides-before ]]; then
    for name in "${MODULES[@]}" "${DISABLED_MODULES[@]}"; do
        if [[ -f $backup/dkms-overrides-before/$name.conf ]]; then
            cp -a --remove-destination "$backup/dkms-overrides-before/$name.conf" "/etc/dkms/$name.conf"
        else
            rm -f -- "/etc/dkms/$name.conf"
        fi
    done
fi
while IFS= read -r entry; do
    [[ $entry == *": installed"* ]] || continue
    package=${entry%%,*}
    name=${package%%/*}
    case "$name" in
        ipu6-drivers|usbio|ipu-bridge|int3472|intel-cvs-led|ov05c10-cvs|vision-drivers)
            /usr/sbin/dkms install -m "$name" -v "${package#*/}" -k "$KERNEL" --force ;;
    esac
done < "$backup/dkms-before.txt"
while IFS= read -r -d '' path; do
    [[ $path == usr/lib/* || $path == usr/include/* || $path == etc/camera/* ||
       $path == etc/tmpfiles.d/camera-hal.conf ]] || die "Invalid backup file path: $path"
    [[ $path != *'/../'* && $path != *'/./'* ]] || die "Invalid backup traversal: $path"
    rm -f -- "/$path"
done < "$backup/installed-files.list0"
tar -C / --no-overwrite-dir --no-same-owner -xzf "$backup/userspace-before.tar.gz"
/sbin/ldconfig
/usr/sbin/depmod -a "$KERNEL"
/usr/sbin/update-initramfs -u -k "$KERNEL"
printf 'Previous stack restored on disk. Save work and fully power-cycle before capture.\n'
printf 'Autoinstall is disabled for the rejected release; review DKMS versions before future updates.\n'
