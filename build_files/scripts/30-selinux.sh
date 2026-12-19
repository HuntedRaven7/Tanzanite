#!/bin/bash
# Install the SELinux policy set for the hardened/systemd profile. No chcon:
# OCI layers cannot carry security.selinux xattrs; bootc applies contexts at
# deploy time from the file contexts shipped in this image.
# Atoms come from packages.toml sections [selinux.base] and [selinux.policy].

set -euo pipefail

# shellcheck source=/dev/null
. /config/00-functions
if [ -r /config/versions.env ]; then
    # shellcheck source=/dev/null
    . /config/versions.env
fi

# MCS is the active store; keep the legacy variable in sync for any older
# sec-policy ebuilds still in the tree.
if ! grep -q '^SELINUX_POLICY_TYPES=' /etc/portage/make.conf; then
    printf '\nSELINUX_POLICY_TYPES="mcs"\n' >>/etc/portage/make.conf
fi
if ! grep -q '^POLICY_TYPES=' /etc/portage/make.conf; then
    printf 'POLICY_TYPES="mcs"\n' >>/etc/portage/make.conf
fi

# no selinuxfs inside a container build: suppress Portage labeling while
# installing the policy packages.
load_pkgs selinux.base
FEATURES="-selinux" \
    run_emerge -vDN --getbinpkg --oneshot "${pkgs[@]}"
load_pkgs selinux.policy
FEATURES="-selinux -sesandbox" \
    run_emerge -vDN --getbinpkg --oneshot "${pkgs[@]}"

install -Dm0644 /system_files/etc/selinux/config /etc/selinux/config

# bootc consumes this marker on the first boot of the deployed system.
touch /.autorelabel
