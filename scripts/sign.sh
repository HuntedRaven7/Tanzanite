#!/usr/bin/env bash
# Sign a pushed image by digest, keyless (OIDC) and optionally with a key.
set -euo pipefail

die() {
  printf 'sign: error: %s\n' "$1" >&2
  exit 1
}

[[ -n "${IMAGE_REF:-}" ]] || die 'IMAGE_REF is required (repository/image, without tag)'
[[ -n "${DIGEST:-}" ]] || die 'DIGEST is required (sha256:<64 hex>)'
[[ "$DIGEST" =~ ^sha256:[0-9a-fA-F]{64}$ ]] \
  || die 'DIGEST must have the form sha256:<64 hex digits>'

: "${CERT_IDENTITY_REGEXP:=^https://github\.com/HuntedRaven7/Tanzanite/\.github/workflows/}"
: "${OIDC_ISSUER:=https://token.actions.githubusercontent.com}"

target="${IMAGE_REF}@${DIGEST}"

command -v cosign >/dev/null 2>&1 || die 'cosign is not available'

cosign sign --yes "$target" || die "keyless signing failed for ${target}"
printf 'sign: keyless signature created for %s\n' "$target"

if [[ -n "${COSIGN_PRIVATE_KEY:-}" ]]; then
  cosign sign --yes --key env://COSIGN_PRIVATE_KEY "$target" \
    || die "keyed signing failed for ${target}"
  printf 'sign: keyed signature created for %s\n' "$target"
fi

cosign verify \
  --certificate-identity-regexp "$CERT_IDENTITY_REGEXP" \
  --certificate-oidc-issuer "$OIDC_ISSUER" \
  "$target" >/dev/null \
  || die "keyless verification failed for ${target}"
printf 'sign: keyless verification passed for %s\n' "$target"
