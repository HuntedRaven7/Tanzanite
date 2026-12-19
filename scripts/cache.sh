#!/usr/bin/env bash
# BST-CI-style Gentoo binpkg cache over an OCI registry (oras).
#   cache.sh ref|check|pull|push [variant] [toolchain]
set -euo pipefail

usage() {
  printf 'usage: %s <ref|check|pull|push> [variant] [toolchain]\n' "${0##*/}" >&2
}

if (( $# < 1 )); then
  usage
  exit 2
fi

cmd="$1"
shift
case "$cmd" in
  ref | check | pull | push) ;;
  *)
    usage
    exit 2
    ;;
esac

variant="${1:-base}"
toolchain="${2:-clang}"

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if [[ -n "${CACHE_KEY:-}" ]]; then
  key="$(printf '%s' "$CACHE_KEY" | tr -d '[:space:]')"
else
  key="$("${script_dir}/cache-key.sh" "$variant" "$toolchain")"
fi
if [[ ! "$key" =~ ^[0-9a-fA-F]{64}$ ]]; then
  printf 'cache: error: invalid cache key %q\n' "$key" >&2
  exit 1
fi

ref="ghcr.io/${CACHE_REPO:-huntedraven7/tanzanite}/cache-${variant}-${toolchain}"
ref_with_key="${ref}:${key}"

cache_dir="${CACHE_DIR:-/var/cache}"
binpkgs_dir="${CACHE_BINPKGS_DIR:-/var/cache/binpkgs}"
archive_name='binpkgs.tar.zst'
sidecar_name='binpkgs.tar.zst.sha256'
binpkg_media_type='application/vnd.tanzanite.binpkg.tar.zst'
sidecar_media_type='application/vnd.tanzanite.binpkg.sha256'

die() {
  printf 'cache: error: %s\n' "$1" >&2
  exit 1
}

# Registry outages are advisory by default; STRICT_CACHE=1 makes them fatal.
cache_fail() {
  if [[ "${STRICT_CACHE:-0}" == "1" ]]; then
    die "$1"
  fi
  printf 'cache: warning: %s\n' "$1" >&2
  return 0
}

# Bounded retry for registry operations only.
retry() {
  local attempts="${CACHE_RETRY_ATTEMPTS:-3}"
  local delay="${CACHE_RETRY_DELAY:-3}"
  local n=0
  if [[ ! "$attempts" =~ ^[0-9]+$ ]]; then attempts=3; fi
  if [[ ! "$delay" =~ ^[0-9]+$ ]]; then delay=3; fi
  if (( attempts < 1 )); then attempts=1; fi
  if (( delay > 30 )); then delay=30; fi
  while :; do
    if "$@"; then return 0; fi
    n=$((n + 1))
    if (( n >= attempts )); then return 1; fi
    sleep "$delay"
  done
}

case "$cmd" in
  ref)
    printf '%s\n' "$ref_with_key"
    exit 0
    ;;

  check)
    if oras manifest fetch "$ref_with_key" >/dev/null 2>&1; then
      exit 0
    fi
    exit 1
    ;;

  pull)
    mkdir -p -- "$cache_dir" || die "cannot create cache directory ${cache_dir}"
    pull_opts=()
    if oras pull --help 2>/dev/null | grep -Eq -- '(^|[[:space:]])-a,|--allow-all'; then
      pull_opts=(-a)
    fi

    if ! (cd -- "$cache_dir" && retry oras pull "${pull_opts[@]}" "$ref_with_key"); then
      cache_fail "cannot pull cache artifact ${ref_with_key}"
      exit 0
    fi

    archive="${cache_dir}/${archive_name}"
    sidecar="${cache_dir}/${sidecar_name}"
    [[ -f "$archive" ]] || die "cache artifact is missing ${archive_name}"
    [[ -f "$sidecar" ]] || die "cache artifact is missing ${sidecar_name}"

    expected="$(awk 'NR == 1 {print $1}' "$sidecar")"
    actual="$(sha256sum -- "$archive" | awk '{print $1}')"
    if [[ ! "$expected" =~ ^[0-9a-fA-F]{64}$ ]]; then
      die "malformed checksum sidecar ${sidecar}"
    fi
    if [[ "$expected" != "$actual" ]]; then
      printf 'cache: error: checksum mismatch for %s (expected %s, got %s)\n' \
        "$archive_name" "$expected" "$actual" >&2
      exit 1
    fi

    mkdir -p -- "$binpkgs_dir" || die "cannot create binpkgs directory ${binpkgs_dir}"
    if ! zstd -d -c -- "$archive" | tar -xf - -C "$binpkgs_dir"; then
      die "failed to extract cache artifact into ${binpkgs_dir}"
    fi
    printf 'cache: restored %s from %s\n' "$binpkgs_dir" "$ref_with_key" >&2
    exit 0
    ;;

  push)
    [[ -d "$binpkgs_dir" ]] || die "no binpkgs directory at ${binpkgs_dir}"

    tmp="$(mktemp -d)" || die 'cannot create temporary directory'
    trap 'rm -rf -- "$tmp"' EXIT

    if ! (cd -- "$binpkgs_dir" && tar -cf - .) | zstd -q -o "${tmp}/${archive_name}"; then
      die 'failed to create binpkgs archive'
    fi
    (cd -- "$tmp" && sha256sum "$archive_name" >"$sidecar_name") \
      || die 'failed to create checksum sidecar'

    pushed=0
    if (cd -- "$tmp" && retry oras push "$ref_with_key" \
      "${archive_name}:${binpkg_media_type}" \
      "${sidecar_name}:${sidecar_media_type}"); then
      pushed=1
    fi
    if (( pushed )) && retry oras tag "$ref_with_key" latest; then
      printf 'cache: published %s (and :latest)\n' "$ref_with_key" >&2
    else
      cache_fail "cannot publish cache artifact ${ref_with_key}"
    fi
    exit 0
    ;;
esac
