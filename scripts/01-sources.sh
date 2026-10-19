#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
case ${1:-} in
    --help) usage '[--plan | --check]'; exit 0 ;;
    --plan|--check|'') ;;
    *) die "Unknown option: $1" ;;
esac
[[ $# -le 1 ]] || die "Too many arguments"
if [[ ${1:-} == --plan ]]; then
    cat "$ROOT/sources/revisions.tsv"
    exit 0
fi
if [[ ${1:-} == --check ]]; then check_sources; exit 0; fi
((EUID != 0)) || die "Run source downloads as your normal user"
mkdir -p "$ROOT/sources/intel"
while IFS=$'\t' read -r name url branch revision; do
    [[ $name == component ]] && continue
    repo="$ROOT/sources/intel/$name"
    if [[ ! -e $repo ]]; then
        git clone --quiet --filter=blob:none --no-checkout --branch "$branch" "$url" "$repo"
        git -C "$repo" switch --quiet -c feature/pb16250-camera "$revision"
        git -C "$repo" branch --set-upstream-to="origin/$branch"
    fi
done < "$ROOT/sources/revisions.tsv"
check_sources
printf 'Reference sources ready. Existing checkouts were not updated or reset.\n'
