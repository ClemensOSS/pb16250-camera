#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
[[ ${1:-} != --help ]] || { usage ''; exit 0; }
[[ $# == 0 ]] || die "Unexpected arguments"
require_root
require_kernel
require_stock_usbio
check_sources
set_release
check_signing
check_autoinstall_overrides ''
stage="$RELEASE/stage"
[[ -f $RELEASE/stage.sha256 ]] || die "Run step 03 first"
manifest=$(cd "$stage" && find . -type f -print0 | sort -z | xargs -0 sha256sum)
[[ $manifest == "$(cat "$RELEASE/stage.sha256")" ]] ||
    die "Staged files changed after the build"
links=$(cd "$stage" && find . -type l -printf '%p -> %l\n' | sort)
[[ $links == "$(cat "$RELEASE/stage-symlinks.txt")" ]] || die "Staged symlinks changed"
for name in "${MODULES[@]}"; do
    status=$(/usr/sbin/dkms status -m "$name" -v "$VERSION" -k "$KERNEL")
    [[ $status == *": built"* || $status == *": installed"* ]] ||
        die "$name/$VERSION is not built; run step 02"
    count=0
    while IFS= read -r -d '' module; do
        [[ -n $(/usr/sbin/modinfo -F signer "$module") ]] || die "Unsigned module: $module"
        count=$((count + 1))
    done < <(find "/var/lib/dkms/$name/$VERSION/$KERNEL" -name '*.ko*' -type f -print0)
    ((count > 0)) || die "No signed build files found for $name"
done
if systemctl is-active --quiet camera-loopback.service; then
    die "Stop camera-loopback.service before installation"
fi
if systemctl list-units --state=active --no-legend 'camera-pipewire@*.service' | grep -q .; then
    die "Stop the camera-pipewire service before installation"
fi
backup="/var/backups/pb16250-camera-$(date +%Y%m%dT%H%M%S)-$$"
mkdir "$backup"
/usr/sbin/dkms status -k "$KERNEL" > "$backup/dkms-before.txt"
printf '%s\n' "$KERNEL" > "$backup/kernel"
printf '%s\n' "$VERSION" > "$backup/version"
install_files=()
previous_files=()
while IFS= read -r -d '' path; do
    destination="/$path"
    canonical="$(realpath -m "$(dirname "$destination")")/$(basename "$destination")"
    owned=no
    if dpkg-query -S "$destination" "$canonical" >/dev/null 2>&1; then owned=yes; fi
    if [[ $owned == yes ]]; then
        if [[ $path == usr/lib/firmware/intel/ipu/*.bin ]]; then
            [[ -r $destination ]] || die "Package-owned camera firmware is missing: $destination"
            printf 'Keeping Debian-packaged camera firmware: %s\n' "$destination"
            continue
        fi
        if [[ -f $stage/$path && ! -L $stage/$path && -f $destination && ! -L $destination ]] &&
            cmp -s "$stage/$path" "$destination"; then
            printf 'Keeping identical package-owned file: %s\n' "$destination"
            continue
        fi
        die "Conflicting package-owned destination: $destination; resolve it before installation"
    fi
    if [[ $path == etc/camera/* && -e $destination ]] &&
        ! cmp -s "$stage/$path" "$destination"; then
        die "Existing camera configuration differs: $destination; review/preserve calibration first"
    fi
    install_files+=("$path")
    if [[ -e $destination || -L $destination ]]; then previous_files+=("$path"); fi
done < <(find "$stage" \( -type f -o -type l \) -printf '%P\0')
((${#install_files[@]} > 0)) || die "No staged files need installation"
printf '%s\0' "${install_files[@]}" > "$backup/installed-files.list0"
if ((${#previous_files[@]})); then
    printf '%s\0' "${previous_files[@]}" > "$backup/previous-files.list0"
else
    : > "$backup/previous-files.list0"
fi
tar -C / -czf "$backup/userspace-before.tar.gz" --null -T "$backup/previous-files.list0"
if [[ -d /lib/modules/$KERNEL/updates/dkms ]]; then
    tar -C "/lib/modules/$KERNEL" -czf "$backup/modules-before.tar.gz" updates/dkms
fi
printf 'Backup: %s\n' "$backup"
install_autoinstall_policy '' "$backup"
for path in "${install_files[@]}"; do
    mkdir -p "$(dirname "/$path")"
    cp -a --remove-destination --no-preserve=ownership "$stage/$path" "/$path"
done
/sbin/ldconfig
systemd-tmpfiles --create /etc/tmpfiles.d/camera-hal.conf
if /usr/sbin/dkms status -m vision-drivers -k "$KERNEL" | grep -q ': installed'; then
    while IFS= read -r entry; do
        old=${entry%%,*}
        /usr/sbin/dkms uninstall -m vision-drivers -v "${old#*/}" -k "$KERNEL"
    done < <(/usr/sbin/dkms status -m vision-drivers -k "$KERNEL" | grep ': installed')
fi
for name in "${MODULES[@]}"; do
    /usr/sbin/dkms install -m "$name" -v "$VERSION" -k "$KERNEL" --force
done
/usr/sbin/depmod -a "$KERNEL"
/usr/sbin/update-initramfs -u -k "$KERNEL"
links=$(env -u LD_LIBRARY_PATH ldd /usr/lib/gstreamer-1.0/libgsticamerasrc.so)
[[ $links != *"not found"* && $links == *"libcamhal.so.0 => /usr/lib/"* ]] ||
    die "Installed HAL dependency resolution is wrong: $links"
/usr/sbin/dkms status -k "$KERNEL"
printf 'Installed on disk, not reloaded. Save work and run sudo poweroff, then power on.\n'
