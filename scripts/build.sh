#!/usr/bin/env bash
# Bundle src/install.sh.in and components/ into the standalone root install.sh.
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
template="$repo_dir/src/install.sh.in"
output="$repo_dir/install.sh"

check_only=0
if [[ ${1:-} == --check ]]; then
    check_only=1
elif (( $# )); then
    printf 'Usage: bash scripts/build.sh [--check]\n' >&2
    exit 2
fi

[[ -f $template ]] || { printf 'Missing template: %s\n' "$template" >&2; exit 1; }

tmp_out=$(mktemp)
trap 'rm -f -- "$tmp_out"' EXIT

while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line =~ ^#\ @@EMBED:(.+)@@$ ]]; then
        rel_path=${BASH_REMATCH[1]}
        embed_file="$repo_dir/$rel_path"
        [[ -f $embed_file ]] || { printf 'Missing embedded file: %s\n' "$rel_path" >&2; exit 1; }
        cat -- "$embed_file"
    else
        printf '%s\n' "$line"
    fi
done < "$template" > "$tmp_out"

bash -n "$tmp_out"

if (( check_only )); then
    if [[ ! -f $output ]] || ! cmp -s -- "$tmp_out" "$output"; then
        printf 'install.sh is out of date. Run: bash scripts/build.sh\n' >&2
        exit 1
    fi
    printf 'install.sh is up to date.\n'
    exit 0
fi

chmod 755 "$tmp_out"
mv -f -- "$tmp_out" "$output"
printf 'Built standalone: %s\n' "$output"
