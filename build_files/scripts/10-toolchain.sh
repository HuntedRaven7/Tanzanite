#!/bin/bash
# Install the selected compiler stack. GCC is always kept as fallback and for
# packages that cannot be built with Clang.
# Atoms come from packages.toml sections [toolchain.clang], [toolchain.gcc] and [common].

set -euo pipefail

# shellcheck source=/dev/null
. /config/00-functions
if [ -r /config/versions.env ]; then
    # shellcheck source=/dev/null
    . /config/versions.env
fi

TOOLCHAIN="${TOOLCHAIN:-clang}"

case "${TOOLCHAIN}" in
    clang)
        load_pkgs toolchain.clang
        run_emerge -vDN --getbinpkg "${pkgs[@]}"
        ;;
    gcc)
        load_pkgs toolchain.gcc
        run_emerge -vDN --getbinpkg "${pkgs[@]}"
        ;;
    *)
        die "TOOLCHAIN must be clang or gcc (got ${TOOLCHAIN})"
        ;;
esac

load_pkgs common
run_emerge -vDN --getbinpkg "${pkgs[@]}"

# Clang now exists, so switch from the GCC bootstrap configuration to the
# machine-specific ThinLTO + USE="lto pgo" configuration for @world.
if [ "${TOOLCHAIN}" = clang ]; then
    install -m 0644 /config/make.conf.clang /etc/portage/make.conf
fi
