#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
output=/usr/src
prepare_only=no
case $# in
    0) ;;
    1) [[ $1 == --help ]] || die "Unknown option: $1"
       usage '[--prepare-only --output NEW_PARENT]'; exit 0 ;;
    3) [[ $1 == --prepare-only && $2 == --output ]] || die "Expected --prepare-only --output DIR"
       prepare_only=yes; output=$(realpath -m "$3") ;;
    *) die "Expected no arguments or --prepare-only --output DIR" ;;
esac
require_kernel
require_stock_usbio
check_sources
set_release
if [[ $prepare_only != yes ]]; then
    require_root
    check_autoinstall_overrides ''
fi
[[ $output != / && $output != "$HOME" && $output != "$ROOT" ]] || die "Unsafe output directory"
for name in "${MODULES[@]}"; do
    [[ ! -e $output/$name-$VERSION ]] || die "Source directory already exists: $output/$name-$VERSION"
done
mkdir -p "$output"
for name in "${MODULES[@]}"; do mkdir "$output/$name-$VERSION"; done
ipu="$output/ipu6-drivers-$VERSION"
bridge="$output/ipu-bridge-$VERSION"
int3472="$output/int3472-$VERSION"
cvs="$output/intel-cvs-led-$VERSION"
sensor="$output/ov05c10-cvs-$VERSION"
git -C "$ROOT/sources/intel/ipu6-drivers" archive HEAD drivers include patches Makefile dkms.conf LICENSE |
    tar -x -C "$ipu"
cp -a "$ROOT/sources/kernel/ipu-bridge/." "$bridge/"
cp -a "$ROOT/sources/kernel/int3472/." "$int3472/"
cp -a "$ROOT/sources/kernel/cvs/." "$cvs/"
cp "$ROOT/sources/intel/ipu6-drivers/drivers/media/i2c/ov05c10.c" "$sensor/"
for target in "$bridge" "$int3472" "$cvs"; do cp "$ROOT/sources/kernel/GPL-2.0" "$target/"; done
patch --batch --forward --fuzz=0 -p1 -d "$bridge" < "$ROOT/patches/ipu-bridge-ov05c10-link-frequency.patch"
patch --batch --forward --fuzz=0 -p1 -d "$int3472" < "$ROOT/patches/int3472-handshake-delay.patch"
patch --batch --forward --fuzz=0 -p1 -d "$cvs" < "$ROOT/patches/cvs-legacy-protocol-host-id.patch"
patch --batch --forward --fuzz=0 -p1 -d "$cvs" < "$ROOT/patches/cvs-ownership-handshake-debug.patch"
patch --batch --forward --fuzz=0 -p1 -d "$sensor" < "$ROOT/patches/ov05c10-control-runtime-pm.patch"
printf 'obj-m += ipu-bridge.o\n' > "$bridge/Makefile"
printf 'obj-m += ov05c10.o\n' > "$sensor/Makefile"
sed -i -e "s/^PACKAGE_VERSION=.*/PACKAGE_VERSION=\"$VERSION\"/" "$ipu/dkms.conf"
cat >> "$ipu/dkms.conf" <<'EOF'
MAKE="make KERNELRELEASE=${kernelver} KERNEL_SRC=/lib/modules/${kernelver}/build"
CLEAN="make KERNELRELEASE=${kernelver} KERNEL_SRC=/lib/modules/${kernelver}/build clean"
EOF
cat "$ROOT/config/dkms-autoinstall.conf" >> "$ipu/dkms.conf"
write_config() {
    local target=$1 name=$2 options=$3 module index=0
    shift 3
    cat > "$target/dkms.conf" <<EOF
PACKAGE_NAME="$name"
PACKAGE_VERSION="$VERSION"
MAKE="make -C /lib/modules/\${kernelver}/build M=\${dkms_tree}/\${PACKAGE_NAME}/\${PACKAGE_VERSION}/build $options modules"
CLEAN="make -C /lib/modules/\${kernelver}/build M=\${dkms_tree}/\${PACKAGE_NAME}/\${PACKAGE_VERSION}/build clean"
EOF
    for module in "$@"; do
        printf 'BUILT_MODULE_NAME[%s]="%s"\nDEST_MODULE_LOCATION[%s]="/updates"\n' \
            "$index" "$module" "$index" >> "$target/dkms.conf"
        index=$((index + 1))
    done
    cat "$ROOT/config/dkms-autoinstall.conf" >> "$target/dkms.conf"
}
write_config "$bridge" ipu-bridge '' ipu-bridge
write_config "$int3472" int3472 'CONFIG_INTEL_SKL_INT3472=m' \
    intel_skl_int3472_discrete intel_skl_int3472_tps68470 intel_skl_int3472_common
write_config "$cvs" intel-cvs-led 'CONFIG_VIDEO_INTEL_CVS=m' intel_cvs
write_config "$sensor" ov05c10-cvs '' ov05c10
printf 'Prepared release %s\n' "$VERSION"
if [[ $prepare_only == yes ]]; then
    printf 'No DKMS registration, build, signing, or installation performed.\n'
    exit 0
fi
for name in "${MODULES[@]}"; do
    /usr/sbin/dkms add -m "$name" -v "$VERSION"
    /usr/sbin/dkms build -m "$name" -v "$VERSION" -k "$KERNEL"
done
[[ -r /var/lib/dkms/mok.pub ]] || die "Expected DKMS signing certificate /var/lib/dkms/mok.pub"
for name in "${MODULES[@]}"; do
    count=0
    while IFS= read -r -d '' module; do
        [[ -n $(/usr/sbin/modinfo -F signer "$module") ]] || die "Unsigned module: $module"
        count=$((count + 1))
    done < <(find "/var/lib/dkms/$name/$VERSION/$KERNEL" -name '*.ko*' -type f -print0)
    ((count > 0)) || die "No built modules found for $name"
done
printf 'Built and signed, not installed. Check/enroll the MOK before step 04.\n'
printf 'sudo mokutil --ignore-keyring --test-key /var/lib/dkms/mok.pub\n'
