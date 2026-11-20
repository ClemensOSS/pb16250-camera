#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
set -euo pipefail

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
[[ $# == 2 ]] || die "Usage: bash scripts/extract-kernel-sources.sh ARCHIVE NEW_DIRECTORY"
archive=$(realpath "$1")
target=$(realpath -m "$2")
[[ -r $archive ]] || die "Cannot read kernel source archive: $archive"
[[ ! -e $target && ! -L $target ]] || die "Destination already exists: $target"
expected=76df1affb19f24926949369be1d74b60071c963c598ce8780bddd4bbf0fc3bc4
[[ $(sha256sum "$archive" | cut -d ' ' -f1) == "$expected" ]] ||
    die "Archive differs from linux-source-7.3=7.3.4-1~bpo13+1; audit patches first"
trap 'printf "ERROR: Extraction failed at line %s; partial destination retained: %s\n" "$LINENO" "$target" >&2' ERR

mkdir -p "$target"
mkdir "$target/ipu-bridge" "$target/cvs"
tar -xJf "$archive" -C "$target/ipu-bridge" --strip-components=5 \
    linux-source-7.3/drivers/media/pci/intel/ipu-bridge.c
tar -xJf "$archive" -C "$target/cvs" --strip-components=5 \
    linux-source-7.3/drivers/media/i2c/cvs/core.c \
    linux-source-7.3/drivers/media/i2c/cvs/v4l2.c \
    linux-source-7.3/drivers/media/i2c/cvs/icvs.h \
    linux-source-7.3/drivers/media/i2c/cvs/Makefile
tar -xJf "$archive" -C "$target" --strip-components=3 \
    linux-source-7.3/LICENSES/preferred/GPL-2.0
(
    cd "$target"
    find ipu-bridge cvs GPL-2.0 -type f -print0 |
        sort -z | xargs -0 sha256sum > SHA256SUMS
)
printf 'Extracted clean kernel components to %s\nNothing patched, built, or installed.\n' "$target"
