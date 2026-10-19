#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
[[ $# == 1 ]] || { echo 'Usage: bash scripts/sbuild-packages.sh SOURCE_OUTPUT_DIRECTORY' >&2; exit 2; }
output=$(realpath "$1")
[[ -f $output/build-order.tsv ]] || { echo 'Export sources with build-debs.sh first.' >&2; exit 1; }
chroot="$root/build/sbuild/trixie-amd64.tar.zst"
if [[ ! -s $chroot ]]; then
    mkdir -p "$(dirname "$chroot")"
    mmdebstrap --mode=unshare --variant=buildd --architectures=amd64 \
        --include=ca-certificates --skip=output/dev trixie "$chroot" \
        https://deb.debian.org/debian
fi
mkdir -p "$output/repo"
while IFS=$'\t' read -r source version; do
    (
        cd "$output/$source"
        extra=()
        if compgen -G "$output/repo/*.deb" >/dev/null; then
            extra=(--extra-package="$output/repo")
        fi
        sbuild --chroot-mode=unshare --chroot="$chroot" --dist=trixie --arch=amd64 \
            --arch-all --no-source --jobs="${JOBS:-4}" "${extra[@]}" "${source}_${version}.dsc"
        # A failed sbuild never seeds the next build's dependency repository.
        cp ./*.deb "$output/repo/"
    )
done < "$output/build-order.tsv"
printf 'All source packages built. Installable binaries: %s/repo\n' "$output"
