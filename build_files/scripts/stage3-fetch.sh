#!/bin/sh
# Fetch and verify the hardened SELinux/systemd stage3 into /stage3.
# Runs only inside the throwaway BUILD_HELPER stage; no downloads survive into
# the final image. STAGE3_BASE is provided by the matching build ARG.

set -euo pipefail

: "${STAGE3_BASE:?STAGE3_BASE must be set}"

apk add --no-cache curl tar xz

pointer=$(curl -fsSL "${STAGE3_BASE}/latest-stage3-amd64-hardened-selinux-systemd.txt")
# The pointer file is PGP clearsigned; select the stage3 line explicitly so
# the "-----BEGIN PGP SIGNED MESSAGE-----" armor is never mistaken for a name.
tarball=$(printf '%s\n' "${pointer}" | awk '/^stage3-.*\.tar\.xz([[:space:]]|$)/ { print $1; exit }')
test -n "${tarball}" || { printf 'no stage3 in pointer file\n' >&2; exit 1; }

curl -fsSL -o /stage3.tar.xz "${STAGE3_BASE}/${tarball}"
curl -fsSL -o /stage3.tar.xz.sha256 "${STAGE3_BASE}/${tarball}.sha256"

# The .sha256 file is also PGP clearsigned; take the hash whose second field
# names the tarball, never the armor line.
expected=$(awk -v want="${tarball}" '$2 == want && length($1) == 64 && $1 ~ /^[0-9a-f]+$/ { print $1; exit }' /stage3.tar.xz.sha256)
test -n "${expected}" || { printf 'empty upstream sha256\n' >&2; exit 1; }
printf '%s  /stage3.tar.xz\n' "${expected}" | sha256sum -c -

mkdir -p /stage3
# Device nodes in the stage3 tarball cannot be mknod'd inside a runner
# container. bootc supplies /dev at boot, so they are never needed in the image.
tar -xpf /stage3.tar.xz -C /stage3 --numeric-owner --exclude='./dev/*'
rm -f /stage3.tar.xz /stage3.tar.xz.sha256
