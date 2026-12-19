#!/bin/bash
# Bring @world to the testing (~amd64) set and add explicit boot/desktop
# runtime packages. Any emerge failure aborts the image build.
# Atoms come from packages.toml sections [base] and [desktop].

set -euo pipefail

# shellcheck source=/dev/null
. /config/00-functions
if [ -r /config/versions.env ]; then
    # shellcheck source=/dev/null
    . /config/versions.env
fi

VARIANT="${VARIANT:-base}"
TOOLCHAIN="${TOOLCHAIN:-clang}"

# EMERGE_DEFAULT_OPTS in make.conf already requests --getbinpkg; pass it
# explicitly so the script is correct even with that option overridden.
run_emerge -vDN --getbinpkg @world

load_pkgs base
run_emerge -vDN --getbinpkg "${pkgs[@]}"

case "${VARIANT}" in
    base) ;;
    desktop | desktop-nvidia)
        load_pkgs desktop
        run_emerge -vDN --getbinpkg "${pkgs[@]}"
        ;;
    *)
        die "unknown VARIANT ${VARIANT}"
        ;;
esac

printf 'Toolchain: %s, variant: %s\n' "${TOOLCHAIN}" "${VARIANT}"
