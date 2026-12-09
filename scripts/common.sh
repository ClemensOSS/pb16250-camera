#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
# shellcheck disable=SC2034
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
MIN_KERNEL=7.3.4
REFERENCE_KERNEL=7.3.4+deb13-amd64
KERNEL=$(uname -r)
DEBIAN_VERSION=7.3.4-1~bpo13+1
MODULES=(ipu6-drivers ipu-bridge intel-cvs-led ov05c10-cvs)
# DKMS packages that must not replace stock modules. Releases up to 7.2.6
# shipped int3472; Linux 7.3 provides its handshake delay itself.
DISABLED_MODULES=(int3472 usbio vision-drivers)
POLICY_HEADER='# PB16250 camera autoinstall policy'
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
trap 'printf "ERROR: Failed at line %s. Stop and inspect the output; no automatic rollback.\n" "$LINENO" >&2' ERR

require_root() { ((EUID == 0)) || die "Run this step with sudo"; }
require_kernel() {
    dpkg --compare-versions "${KERNEL%%[-+]*}" ge "$MIN_KERNEL" ||
        die "Boot kernel $MIN_KERNEL or newer; running $KERNEL"
    [[ $(cat /sys/class/dmi/id/product_name) == "Dell Pro 16 Plus PB16250" ]] ||
        die "This recipe is restricted to Dell Pro 16 Plus PB16250"
    [[ -d /lib/modules/$KERNEL/build ]] || die "Matching kernel headers are missing"
}
require_stock_usbio() {
    local module filename
    for module in usbio gpio-usbio i2c-usbio; do
        filename=$(/usr/sbin/modinfo -k "$KERNEL" -F filename "$module") ||
            die "Debian USBIO module is missing: $module"
        case "$filename" in
            /lib/modules/"$KERNEL"/kernel/*|/usr/lib/modules/"$KERNEL"/kernel/*) ;;
            *) die "$module still uses a replacement at $filename; uninstall USBIO DKMS first" ;;
        esac
    done
}
check_sources() {
    local name url branch revision repo
    while IFS=$'\t' read -r name url branch revision; do
        [[ $name == component ]] && continue
        repo="$ROOT/sources/intel/$name"
        [[ -d $repo/.git ]] || die "Missing $name; run step 01"
        [[ $(git -C "$repo" rev-parse HEAD) == "$revision" ]] ||
            die "$name differs from sources/revisions.tsv; review the update first"
        [[ $(git -C "$repo" remote get-url origin) == "$url" ]] ||
            die "$name origin differs from sources/revisions.tsv"
        [[ $(git -C "$repo" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}') == "origin/$branch" ]] ||
            die "$name must track origin/$branch"
        [[ -z $(git -C "$repo" status --porcelain) ]] ||
            die "$name has local edits/build artifacts; use clean source checkouts"
    done < "$ROOT/sources/revisions.tsv"
    (cd "$ROOT/sources/kernel" && sha256sum --check --quiet SHA256SUMS)
}
set_release() {
    local digest
    digest=$(
        cd "$ROOT"
        sha256sum sources/revisions.tsv sources/kernel/SHA256SUMS \
            patches/*.patch config/dkms-*.conf scripts/common.sh scripts/[0-9]*.sh |
            sha256sum | cut -c1-12
    )
    VERSION="$MIN_KERNEL+pb16250.$digest"
    RELEASE="$ROOT/build/$VERSION"
}
check_mok_enrollment() {
    local certificate=$1 output result
    [[ -r $certificate ]] || die "DKMS MOK certificate is missing: $certificate"
    if output=$(LC_ALL=C mokutil --ignore-keyring --test-key "$certificate"); then
        result=0
    else
        result=$?
    fi
    printf '%s\n' "$output"
    case "$output" in
        "$certificate is already enrolled"|"$certificate is already in db")
            [[ $result == 0 || $result == 1 ]] ||
                die "Cannot confirm MOK enrollment: mokutil exited $result" ;;
        "$certificate is not enrolled"|"$certificate is already in the enrollment request")
            die "Enroll $certificate using mokutil --import and the boot MOK manager first" ;;
        *) die "Cannot confirm MOK enrollment (mokutil exited $result); inspect its output" ;;
    esac
}
check_signing() {
    local state
    state=$(mokutil --sb-state)
    printf '%s\n' "$state"
    if [[ $state == *"SecureBoot enabled"* ]]; then
        check_mok_enrollment /var/lib/dkms/mok.pub
    elif [[ $state != *"SecureBoot disabled"* ]]; then
        die "Cannot determine Secure Boot state"
    fi
}
policy_for() {
    local name
    for name in "${DISABLED_MODULES[@]}"; do
        [[ $1 != "$name" ]] || { printf '%s\n' "$ROOT/config/dkms-vision-disabled.conf"; return; }
    done
    printf '%s\n' "$ROOT/config/dkms-autoinstall.conf"
}
uninstall_disabled_modules() {
    local name entry package
    for name in "${DISABLED_MODULES[@]}"; do
        [[ $name != usbio ]] || continue
        while IFS= read -r entry; do
            [[ $entry == *": installed"* ]] || continue
            package=${entry%%,*}
            /usr/sbin/dkms uninstall -m "$name" -v "${package#*/}" -k "$KERNEL"
        done < <(/usr/sbin/dkms status -m "$name" -k "$KERNEL")
    done
}
check_autoinstall_overrides() {
    local prefix=${1:-} name file policy
    [[ ! -e $prefix/etc/dkms/no-autoinstall ]] ||
        die "DKMS autoinstall is globally disabled by $prefix/etc/dkms/no-autoinstall; review it first"
    for name in "${MODULES[@]}" "${DISABLED_MODULES[@]}"; do
        policy=$(policy_for "$name")
        for file in "$prefix/etc/dkms/$name"*.conf; do
            [[ -e $file || -L $file ]] || continue
            [[ $file == "$prefix/etc/dkms/$name.conf" && ! -L $file ]] ||
                die "Review version/kernel-specific or symlinked DKMS override: $file"
            # Policies written by earlier releases of this recipe may be replaced.
            cmp -s "$policy" "$file" || [[ $(head -n 1 "$file") == "$POLICY_HEADER" ]] ||
                die "Existing DKMS override needs manual review: $file"
        done
    done
}
install_autoinstall_policy() {
    local prefix=$1 backup=$2 name policy destination
    mkdir -p "$prefix/etc/dkms" "$backup/dkms-overrides-before"
    for name in "${MODULES[@]}" "${DISABLED_MODULES[@]}"; do
        policy=$(policy_for "$name")
        destination="$prefix/etc/dkms/$name.conf"
        if [[ -e $destination ]]; then
            cp -a "$destination" "$backup/dkms-overrides-before/$name.conf"
        fi
        install -m 0644 "$policy" "$destination"
    done
}
usage() { printf 'Usage: bash %s %s\n' "$(basename "$0")" "$1"; }
