#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
set -euo pipefail
directory=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
destdir=
case "${1:-}" in
    --help)
        echo 'Usage: sudo bash scripts/install-pipewire-camera.sh'
        echo '       bash scripts/install-pipewire-camera.sh --destdir DIR'
        echo 'Build/install the demand provider. Does not start or enable services.'
        exit 0 ;;
    --destdir)
        [[ $# == 2 && -n $2 ]] || { echo '--destdir needs a directory' >&2; exit 1; }
        destdir=$(realpath -m "$2")
        [[ $destdir != / ]] || { echo 'Use normal installation for /' >&2; exit 1; } ;;
    "")
        [[ $# == 0 ]] || { echo 'Unexpected arguments' >&2; exit 1; }
        ((EUID == 0)) || { echo 'Run with sudo' >&2; exit 1; }
        /usr/bin/gst-inspect-1.0 icamerasrc >/dev/null
        ;;
    *) echo 'Unknown arguments; use --help' >&2; exit 1 ;;
esac
pkg-config --exists libpipewire-0.3 gstreamer-app-1.0 gstreamer-video-1.0 || {
    echo 'Missing development packages: install libpipewire-0.3-dev, libspa-0.2-dev and GStreamer development packages.' >&2
    exit 1
}
make -C "$directory/pipewire-camera"

install_file() {
    local source=$1 destination=$2 mode=$3
    if [[ -e $destination ]]; then
        cp -a "$destination" "$destination.before-$(date +%Y%m%dT%H%M%S)-$$"
    fi
    install -D -m "$mode" "$source" "$destination"
}
install_file "$directory/pipewire-camera/camera-provider" \
    "$destdir/usr/local/libexec/ipu6-camera-provider" 0755
install_file "$directory/camera-pipewire@.service" \
    "$destdir/etc/systemd/system/camera-pipewire@.service" 0644
install_file "$directory/camera-hal.conf" \
    "$destdir/etc/tmpfiles.d/camera-hal.conf" 0644
if [[ -z $destdir ]]; then
    systemd-tmpfiles --create /etc/tmpfiles.d/camera-hal.conf
    systemctl daemon-reload
    echo 'Installed. No services started/enabled; existing enablement was not changed.'
    echo "Start from your desktop terminal: sudo systemctl start \"camera-pipewire@\$(id -u).service\""
else
    echo "Staged under $destdir; no system services changed."
fi
