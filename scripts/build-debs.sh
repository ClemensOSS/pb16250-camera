#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
# shellcheck source=scripts/common.sh
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
source_only=no
output="$ROOT/build/packages"
while (($#)); do
    case $1 in
        --source-only) source_only=yes; shift ;;
        --output) [[ $# -ge 2 ]] || die '--output requires a new directory'
                  output=$(realpath -m "$2"); shift 2 ;;
        --help) printf 'Usage: bash scripts/build-debs.sh [--source-only] [--output NEW_DIR]\n'
                printf 'Export independent source packages and build in dependency order with sbuild.\n'
                exit 0 ;;
        *) die "Unknown argument: $1" ;;
    esac
done
((EUID != 0)) || die 'Run package builds as your normal user'
check_sources
[[ ! -e $output ]] || die "Output already exists: $output; choose a new directory"
python3 "$ROOT/scripts/export-debian-sources.py" "$output"
if [[ $source_only == no ]]; then
    bash "$ROOT/scripts/sbuild-packages.sh" "$output"
fi
