#!/bin/bash
# NVIDIA layer: open kernel module configuration, userspace packages from
# packages.toml and a modeset-aware initramfs rebuild.

set -euo pipefail

# shellcheck source=/dev/null
. /config/00-functions

mkdir -p /etc/modprobe.d
cat > /etc/modprobe.d/nvidia.conf <<'EOF'
options nvidia_drm modeset=1
blacklist nouveau
EOF

# Pick the kernel eselect reports when available; the emerge below may have
# installed a new one.
if command -v eselect >/dev/null 2>&1 && eselect kernel list >/dev/null 2>&1; then
    eselect kernel set 1
fi

load_pkgs nvidia
run_emerge -vDN --getbinpkg "${pkgs[@]}"

kver=$(find /usr/lib/modules -mindepth 1 -maxdepth 1 -type d -printf '%f\n' -quit)
test -n "${kver}" || die "no kernel tree in /usr/lib/modules"
DRACUT_NO_XATTR=1 dracut -vf "/usr/lib/modules/${kver}/initramfs.img" "${kver}"

bootc container lint
