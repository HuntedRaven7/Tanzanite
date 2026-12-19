#!/bin/bash
# Drop build-time residue without touching PKGDIR or any SELinux context data.

set -euo pipefail

# shellcheck source=/dev/null
. /config/00-functions
if [ -r /config/versions.env ]; then
    # shellcheck source=/dev/null
    . /config/versions.env
fi

PKGDIR=/var/cache/binpkgs

mkdir -p "${PKGDIR}"

# Removes build trees and temporary downloads; keeps PKGDIR and SELinux state.
script_cleanup

# Never remove /etc/selinux, /.autorelabel or /var/cache/binpkgs: bootc reads
# the contexts and relabel marker at deploy time, and binpkgs are the cache.
test -d /etc/selinux || die "SELinux contexts missing"
test -f /.autorelabel || die "autorelabel marker missing"
test -d "${PKGDIR}" || die "PKGDIR missing"
