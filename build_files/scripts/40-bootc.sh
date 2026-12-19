#!/bin/bash
# Install the bootc runtime, kernel, dracut modules and bootc filesystem
# layout. Everything here is image content; no /boot files are kept.
# Atoms come from packages.toml section [bootc]; bootc itself is built from git.

set -euo pipefail

# shellcheck source=/dev/null
. /config/00-functions
if [ -r /config/versions.env ]; then
    # shellcheck source=/dev/null
    . /config/versions.env
fi
: "${BOOTC_VERSION:?BOOTC_VERSION must be provided by ARG or versions.env}"

DRACUT_MODULES=/usr/lib/dracut/modules.d
KERNEL_MODULES=/usr/lib/modules

load_pkgs bootc
run_emerge -vDN --getbinpkg "${pkgs[@]}"

# bootc is not packaged for Gentoo; build it from the pinned git ref and keep
# only the installed result (the compile tree would otherwise bloat the image).
rm -rf /tmp/bootc
git init -q /tmp/bootc
git -C /tmp/bootc remote add origin https://github.com/bootc-dev/bootc.git
git -C /tmp/bootc fetch -q --depth 1 origin "${BOOTC_VERSION}"
git -C /tmp/bootc checkout -q --detach FETCH_HEAD
make -C /tmp/bootc bin install-all DISABLE_DOCS=1

# Gentoo's dracut does not ship the upstream bootc/ostree modules.
mkdir -p "${DRACUT_MODULES}/51bootc" "${DRACUT_MODULES}/90ostree"
cp /tmp/bootc/crates/initramfs/dracut/module-setup.sh \
    "${DRACUT_MODULES}/51bootc/module-setup.sh"
if [ -f /tmp/bootc/crates/initramfs/bootc-root-setup.service ]; then
    install -Dm0644 /tmp/bootc/crates/initramfs/bootc-root-setup.service \
        /usr/lib/systemd/system/bootc-root-setup.service
fi
curl -fsSL -o "${DRACUT_MODULES}/90ostree/module-setup.sh" \
    https://raw.githubusercontent.com/ostreedev/ostree/main/src/boot/dracut/module-setup.sh
curl -fsSL -o "${DRACUT_MODULES}/90ostree/ostree.conf" \
    https://raw.githubusercontent.com/ostreedev/ostree/main/src/boot/dracut/ostree.conf

install -Dm0644 /system_files/usr/lib/dracut/dracut.conf.d/50-tanzanite.conf \
    /usr/lib/dracut/dracut.conf.d/50-tanzanite.conf
install -Dm0644 /system_files/usr/lib/tmpfiles.d/tanzanite.conf \
    /usr/lib/tmpfiles.d/tanzanite.conf
install -Dm0644 /system_files/etc/systemd/system-preset/50-tanzanite.preset \
    /usr/lib/systemd/system-preset/50-tanzanite.preset

kver=$(find "${KERNEL_MODULES}" -mindepth 1 -maxdepth 1 -type d -print -quit | xargs -r basename)
if [ -z "${kver}" ] || [ ! -f "${KERNEL_MODULES}/${kver}/modules.dep" ]; then
    die "no prepared kernel tree under ${KERNEL_MODULES}"
fi

# The dist-kernel keeps vmlinuz in /boot; bootc reads it from the module tree.
if [ ! -f "${KERNEL_MODULES}/${kver}/vmlinuz" ]; then
    for candidate in /boot/vmlinuz-* /boot/vmlinuz; do
        if [ -f "${candidate}" ]; then
            cp "${candidate}" "${KERNEL_MODULES}/${kver}/vmlinuz"
            break
        fi
    done
fi
test -f "${KERNEL_MODULES}/${kver}/vmlinuz" || {
    die "no vmlinuz for ${kver}"
}

# Composefs root with a read-only sysroot; dracut reads this before it builds.
mkdir -p /usr/lib/ostree /sysroot
cat >/usr/lib/ostree/prepare-root.conf <<'EOF'
[composefs]
enabled = true

[sysroot]
readonly = true
EOF

# bootc/ostree layout: /var holds mutable state and /boot is never shipped.
for link in root home opt srv mnt usr/local; do
    rm -rf "/${link}"
done
rm -rf /boot
mkdir -p /boot /var/tmp /var/roothome /var/home /var/opt /var/srv /var/mnt /var/usrlocal
chmod 1777 /var/tmp
chmod 0700 /var/roothome
ln -sfnT sysroot/ostree /ostree
ln -sfnT var/roothome /root
ln -sfnT var/home /home
ln -sfnT var/opt /opt
ln -sfnT var/srv /srv
ln -sfnT var/mnt /mnt
mkdir -p /usr
ln -sfnT ../var/usrlocal /usr/local

# Explicit kernel version: dracut would otherwise use the build host's kernel.
DRACUT_NO_XATTR=1 dracut -vf "${KERNEL_MODULES}/${kver}/initramfs.img" "${kver}"
test -s "${KERNEL_MODULES}/${kver}/initramfs.img" || {
    die "initramfs generation failed"
}
if command -v lsinitrd >/dev/null 2>&1; then
    lsinitrd "${KERNEL_MODULES}/${kver}/initramfs.img" >/tmp/initramfs.list
    grep -qEi 'ostree|bootc' /tmp/initramfs.list || {
        die "initramfs has no ostree/bootc payload"
    }
    rm -f /tmp/initramfs.list
fi

rm -rf /tmp/bootc /root/.cargo /root/.rustup /var/tmp/portage

bootc container lint
