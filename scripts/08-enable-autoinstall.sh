#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
prefix=
case $# in
    0) ;;
    1) case $1 in
           --help) usage '[--plan | --destdir NEW_STAGING_ROOT]'; exit 0 ;;
           --plan)
               printf 'Enable four camera DKMS packages for kernels >= %s; use Debian USBIO.\n' "$MIN_KERNEL"
               printf 'Disable USBIO, INT3472 and legacy vision-drivers replacements; use stock modules.\n'
               printf 'Exclude unpatched OV05C10 from ipu6-drivers; retain the separate patched sensor.\n'
               printf 'Write backed-up /etc/dkms overrides only; no build, install, reload, or apt changes.\n'
               /usr/sbin/dkms status -k "$KERNEL"
               exit 0 ;;
           *) die "Unknown option: $1" ;;
       esac ;;
    2) [[ $1 == --destdir ]] || die "Expected --destdir DIR"
       prefix=$(realpath -m "$2")
       [[ $prefix != / && $prefix != "$HOME" && $prefix != "$ROOT" && ! -e $prefix ]] ||
           die "Staging root must be a new directory, not /, HOME, or the workspace" ;;
    *) die "Unexpected arguments" ;;
esac
if [[ -z $prefix ]]; then
    require_root
    require_kernel
    require_stock_usbio
    check_signing
    for name in "${MODULES[@]}"; do
        status=$(/usr/sbin/dkms status -m "$name" -k "$KERNEL")
        [[ $status == *": installed"* ]] || die "$name is not installed for $KERNEL"
    done
fi
check_autoinstall_overrides "$prefix"
backup="$prefix/var/backups/pb16250-dkms-autoinstall-$(date +%Y%m%dT%H%M%S)-$$"
mkdir -p "$backup"
install_autoinstall_policy "$prefix" "$backup"
printf 'Autoinstall policy written; previous overrides saved at %s\n' "$backup"
printf 'No modules built, installed, reloaded, or changed on disk.\n'
printf 'Keep matching backports kernel/header metapackages installed and check DKMS build errors.\n'
