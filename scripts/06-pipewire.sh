#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
case $# in
    0) require_root; require_kernel ;;
    1) [[ $1 == --help ]] || die "Unknown option: $1"
       usage '[--destdir DIR]'; exit 0 ;;
    2) [[ $1 == --destdir ]] || die "Expected --destdir DIR" ;;
    *) die "Unexpected arguments" ;;
esac
bash "$ROOT/scripts/install-pipewire-camera.sh" "$@"
printf 'Provider format: 1920x1080 YUY2 at 30 fps; capture starts only for active consumers.\n'
printf "From a normal desktop terminal: sudo systemctl enable --now \"camera-pipewire@\$(id -u).service\"\n"
