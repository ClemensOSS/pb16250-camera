#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
[[ ${1:-} != --help ]] || { usage ''; exit 0; }
[[ $# == 0 ]] || die "Unexpected arguments"
((EUID != 0)) || die "Build userspace as your normal user"
check_sources
set_release
stage="$RELEASE/stage"
[[ ! -e $stage ]] || die "Stage already exists: $stage; inspect a partial build before retrying"
for tool in cmake autoreconf make pkg-config readelf; do
    command -v "$tool" >/dev/null || die "Missing tool: $tool; run step 00"
done
jobs=${JOBS:-4}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || die "JOBS must be a positive integer"
bins="$ROOT/sources/intel/ipu6-camera-bins"
mkdir -p "$stage/usr/lib/firmware/intel/ipu" "$stage/usr/lib/pkgconfig" "$stage/usr/include"
cp "$bins/lib/firmware/intel/ipu/"*.bin "$stage/usr/lib/firmware/intel/ipu/"
cp -a "$bins/lib/"lib* "$stage/usr/lib/"
cp -a "$bins/include/." "$stage/usr/include/"
cp -a "$bins/lib/pkgconfig/." "$stage/usr/lib/pkgconfig/"
for file in "$stage/usr/lib/"lib*.so.*; do
    name=${file##*/}
    ln -sfn "$name" "$stage/usr/lib/${name%.*}"
done
# Only the staged pkg-config files are rewritten to find the staged libraries.
sed -i "s|^prefix=/usr$|prefix=$stage/usr|" "$stage/usr/lib/pkgconfig/"*.pc
export PKG_CONFIG_PATH="$stage/usr/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export LD_LIBRARY_PATH="$stage/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
mkdir "$RELEASE/hal-source"
git -C "$ROOT/sources/intel/ipu6-camera-hal" archive HEAD | tar -x -C "$RELEASE/hal-source"
cmake -S "$RELEASE/hal-source" -B "$RELEASE/hal" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_INSTALL_SYSCONFDIR=/etc \
    -DCMAKE_CXX_FLAGS="-I$stage/usr/include" \
    -DCMAKE_BUILD_RPATH="$stage/usr/lib" -DCMAKE_INSTALL_RPATH=/usr/lib \
    -DBUILD_CAMHAL_ADAPTOR=ON -DBUILD_CAMHAL_PLUGIN=ON \
    -DIPU_VERSIONS='ipu6;ipu6ep;ipu6epmtl' -DUSE_PG_LITE_PIPE=ON
cmake --build "$RELEASE/hal" --parallel "$jobs"
DESTDIR="$stage" cmake --install "$RELEASE/hal"
mkdir "$RELEASE/icamerasrc"
git -C "$ROOT/sources/intel/icamerasrc" archive HEAD | tar -x -C "$RELEASE/icamerasrc"
(
    cd "$RELEASE/icamerasrc"
    autoreconf --force --install
    mkdir build
    cd build
    export CHROME_SLIM_CAMHAL=ON
    export CAMHAL_CFLAGS CAMHAL_LIBS
    CAMHAL_CFLAGS=$(pkg-config --define-variable=prefix="$stage/usr" --cflags libcamhal)
    CAMHAL_LIBS=$(pkg-config --define-variable=prefix="$stage/usr" --libs libcamhal)
    export LDFLAGS="-Wl,--enable-new-dtags,-rpath,/usr/lib"
    ../configure --prefix=/usr --libdir=/usr/lib --enable-gstdrmformat=no
    make -j"$jobs"
    make DESTDIR="$stage" install
)
plugin="$stage/usr/lib/gstreamer-1.0/libgsticamerasrc.so"
readelf -d "$plugin" | grep -E '\(RUNPATH\).*\[/usr/lib\]' ||
    die "icamerasrc RUNPATH does not select /usr/lib"
links=$(ldd "$plugin")
[[ $links != *"not found"* ]] || die "Missing plugin dependencies: $links"
[[ $links == *"libcamhal.so.0 => $stage/usr/lib/"* ]] ||
    die "icamerasrc does not resolve the staged HAL: $links"
sed -i "s|^prefix=$stage/usr$|prefix=/usr|" "$stage/usr/lib/pkgconfig/"*.pc
install -D -m 0644 "$ROOT/config/camera-hal.conf" "$stage/etc/tmpfiles.d/camera-hal.conf"
(
    cd "$stage"
    find . -type f -print0 | sort -z | xargs -0 sha256sum > "$RELEASE/stage.sha256"
    find . -type l -printf '%p -> %l\n' | sort > "$RELEASE/stage-symlinks.txt"
)
printf 'Userspace built and staged at %s; nothing installed.\n' "$stage"
