#!/usr/bin/env bash
# Report cache availability for every variant/toolchain cell.
# Intended for the scheduled readiness workflow: always succeeds, the caller
# decides what to do with the reported misses.
set -uo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cache_sh="${script_dir}/cache.sh"

variants=(base desktop desktop-nvidia)
toolchains=(clang gcc)

missing=()

printf '%-18s %-10s %s\n' 'VARIANT' 'TOOLCHAIN' 'STATUS'
printf '%-18s %-10s %s\n' '-------' '--------' '------'
for variant in "${variants[@]}"; do
  for toolchain in "${toolchains[@]}"; do
    if "$cache_sh" check "$variant" "$toolchain" >/dev/null 2>&1; then
      status='hit'
    else
      status='miss'
      missing+=("${variant}-${toolchain}")
    fi
    printf '%-18s %-10s %s\n' "$variant" "$toolchain" "$status"
  done
done

count="${#missing[@]}"
list="$(IFS=,; printf '%s' "${missing[*]}")"

# A JSON matrix of the exact cells to rebuild, built without jq/python.
matrix=''
for cell in "${missing[@]}"; do
  cell_variant="${cell%-*}"
  cell_toolchain="${cell##*-}"
  entry="$(printf '{"variant":"%s","toolchain":"%s"}' "$cell_variant" "$cell_toolchain")"
  if [[ -n "$matrix" ]]; then
    matrix+=",${entry}"
  else
    matrix="$entry"
  fi
done
matrix="[${matrix}]"

printf 'missing count: %d\n' "$count"
printf 'missing: %s\n' "${list:-none}"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    printf 'missing_count=%d\n' "$count"
    printf 'missing=%s\n' "$list"
    printf 'missing_list=%s\n' "$list"
    printf 'missing_json=%s\n' "$matrix"
    printf 'cache_missing_count=%d\n' "$count"
    printf 'cache_missing=%s\n' "$list"
  } >>"$GITHUB_OUTPUT"
fi

exit 0
