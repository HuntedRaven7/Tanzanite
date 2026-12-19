#!/bin/bash
# Desktop layer: GURU sync, Umbriel/Quickshell/voxtype from packages.toml,
# shell and Umbriel configuration, voxtype user-unit enablement and bootc lint.

set -euo pipefail

# shellcheck source=/dev/null
. /config/00-functions
# shellcheck source=/dev/null
. /config/versions.env
: "${UMBRIEL_COMMIT:?UMBRIEL_COMMIT must be set in versions.env}"

# GURU carries Quickshell; 00-portage.sh seeds the same repo config in base.
mkdir -p /etc/portage/repos.conf
cat > /etc/portage/repos.conf/guru.conf <<'EOF'
[guru]
location = /var/db/repos/guru
sync-type = git
sync-uri = https://github.com/gentoo/guru.git
auto-sync = yes
EOF
emaint sync -r guru

load_pkgs desktop
run_emerge -vDN --getbinpkg "${pkgs[@]}"

install -Dm0644 /system_files/etc/xdg/quickshell/tanzanite/shell.qml \
    /etc/xdg/quickshell/tanzanite/shell.qml
install -Dm0644 /system_files/etc/tanzanite/umbriel/config.toml \
    /etc/tanzanite/umbriel/config.toml

unit=voxtype.service
if [ ! -f "/usr/lib/systemd/user/${unit}" ]; then
    unit=$(find /usr/lib/systemd/user -maxdepth 1 -name '*voxtype*.service' \
        -printf '%f\n' -quit 2>/dev/null)
fi
test -n "${unit}" || die "no voxtype user unit found"
systemctl --global enable "${unit}"

bootc container lint
