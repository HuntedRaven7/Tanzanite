#!/usr/bin/env bash
# Verify image signatures: keyless (OIDC identity + issuer), and keyed when
# a public key is available.
set -uo pipefail

usage() {
  printf 'usage: %s <image-ref> [tag]\n' "${0##*/}" >&2
}

if (( $# < 1 )) || [[ -z "${1:-}" ]]; then
  usage
  exit 2
fi

image="$1"
tag="${2:-latest}"

if [[ "$image" == *@* ]]; then
  target="$image"
else
  # Drop an existing tag so that an explicit tag never produces a double tag.
  image_name="${image##*/}"
  if [[ "$image_name" == *:* ]]; then
    image="${image%:*}"
  fi
  target="${image}:${tag}"
fi

: "${CERT_IDENTITY_REGEXP:=^https://github\.com/HuntedRaven7/Tanzanite/\.github/workflows/}"
: "${OIDC_ISSUER:=https://token.actions.githubusercontent.com}"

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd -- "${script_dir}/.." && pwd)"

# An explicitly set (even empty) COSIGN_PUBLIC_KEY disables auto-detection,
# so keyless-only runs can opt out when cosign.pub lives in the checkout.
pubkey=''
if [[ -n "${COSIGN_PUBLIC_KEY+x}" ]]; then
  pubkey="${COSIGN_PUBLIC_KEY}"
else
  if [[ -f "${repo_root}/cosign.pub" ]]; then
    pubkey="${repo_root}/cosign.pub"
  elif [[ -f "${PWD}/cosign.pub" ]]; then
    pubkey="${PWD}/cosign.pub"
  fi
fi

command -v cosign >/dev/null 2>&1 || {
  printf 'FAIL: cosign is not available\n' >&2
  exit 1
}

failed=0
run_verification() {
  local label="$1"
  shift
  local output
  if output="$("$@" 2>&1)"; then
    printf 'PASS: %s: %s\n' "$label" "$target"
  else
    printf 'FAIL: %s: %s\n' "$label" "$target" >&2
    if [[ -n "$output" ]]; then
      printf '%s\n' "$output" >&2
    fi
    failed=1
  fi
}

run_verification 'keyless signature' cosign verify \
  --certificate-identity-regexp "$CERT_IDENTITY_REGEXP" \
  --certificate-oidc-issuer "$OIDC_ISSUER" \
  "$target"

if [[ -n "$pubkey" ]]; then
  run_verification 'keyed signature' cosign verify --key "$pubkey" "$target"
else
  printf 'SKIP: keyed signature (no cosign.pub)\n'
fi

if (( failed )); then
  printf 'VERIFY FAILED: %s\n' "$target" >&2
  exit 1
fi
printf 'VERIFY PASSED: %s\n' "$target"
