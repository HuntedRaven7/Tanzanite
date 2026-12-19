#!/usr/bin/env bash
# Compute the deterministic binpkg cache key for a variant/toolchain pair.
# The key is stable across machines: only relative paths and file contents are
# hashed, never the absolute location of the checkout.
set -euo pipefail

usage() {
  printf 'usage: %s <variant> <toolchain>\n' "${0##*/}" >&2
}

if (( $# != 2 )) || [[ -z "${1:-}" || -z "${2:-}" ]]; then
  usage
  exit 2
fi

variant="$1"
toolchain="$2"

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="${REPO_ROOT:-${script_dir}/..}"
repo_root="$(cd -- "$repo_root" && pwd)"

# STAGE3_BASE participates in the key; source versions.env without leaking
# any of its own output or tripping nounset on unrelated definitions.
stage3_base=''
versions_file="${repo_root}/build_files/config/versions.env"
if [[ -f "$versions_file" ]]; then
  stage3_base="$(
    set +u
    . "$versions_file" >/dev/null 2>&1
    printf '%s' "${STAGE3_BASE:-}"
  )"
fi

hash_tree() {
  local d
  for d in build_files overlay scripts system_files; do
    if [[ -d "${repo_root}/${d}" ]]; then
      (cd -- "$repo_root" && find -- "$d" -type f -print0)
    fi
  done
}

key="$(
  {
    {
      hash_tree
      # build_files/config/packages.toml is hashed as part of build_files:
      # changing any atom list must invalidate the binpkg cache.
    } | sort -z | (cd -- "$repo_root" && xargs -0 -r sha256sum)
    printf 'STAGE3_BASE=%s\n' "$stage3_base"
    printf 'VARIANT=%s\n' "$variant"
    printf 'TOOLCHAIN=%s\n' "$toolchain"
  } | sha256sum | awk '{print $1}'
)"

printf '%s\n' "$key"
