#!/bin/bash
# Prepare Portage: local tanzanite overlay, GURU, per-toolchain make.conf,
# package.use/package.env and (optionally) a restored binpkg cache.

set -euo pipefail

# shellcheck source=/dev/null
. /config/00-functions
if [ -r /config/versions.env ]; then
    # shellcheck source=/dev/null
    . /config/versions.env
fi

TOOLCHAIN="${TOOLCHAIN:-clang}"
CACHE_HIT="${CACHE_HIT:-0}"
CACHE_KEY="${CACHE_KEY:-}"

case "${TOOLCHAIN}" in
    clang | gcc) ;;
    *)
        die "TOOLCHAIN must be clang or gcc (got ${TOOLCHAIN})"
        ;;
esac

PORTAGE_DIR=/etc/portage
PKGDIR=/var/cache/binpkgs

mkdir -p "${PORTAGE_DIR}/repos.conf" \
    "${PORTAGE_DIR}/package.use" \
    "${PORTAGE_DIR}/package.env" \
    "${PORTAGE_DIR}/env" \
    /var/db/repos /var/db/repos/guru "${PKGDIR}" /var/cache/distfiles

# The stage3 ships rsync but no git, so the initial Gentoo tree sync must use
# rsync. Later stages install git from the synced tree for overlays and bootc.
cat >"${PORTAGE_DIR}/repos.conf/gentoo.conf" <<'EOF'
[gentoo]
location = /var/db/repos/gentoo
sync-type = rsync
sync-uri = rsync://rsync.gentoo.org/gentoo-portage
auto-sync = yes
EOF

cat >"${PORTAGE_DIR}/repos.conf/tanzanite.conf" <<'EOF'
[tanzanite]
location = /var/db/repos/tanzanite
auto-sync = no
EOF

# GURU needs git, which is not installed until the base layer is complete.
# The desktop stage syncs it explicitly with `emaint sync -r guru`.
cat >"${PORTAGE_DIR}/repos.conf/guru.conf" <<'EOF'
[guru]
location = /var/db/repos/guru
sync-type = git
sync-uri = https://github.com/gentoo/guru.git
auto-sync = no
EOF

# Always bootstrap with GCC: the clang make.conf names a compiler that does
# not exist until 10-toolchain.sh has installed it. That script swaps in the
# clang configuration once the toolchain is available.
make_conf=/config/make.conf.gcc
if [ ! -f "${make_conf}" ]; then
    die "missing ${make_conf}"
fi
install -m 0644 "${make_conf}" "${PORTAGE_DIR}/make.conf"

# /config/package.use and /config/package.env are directories; accept a plain
# file too so older config snapshots still work.
for kind in package.use package.env env; do
    src="/config/${kind}"
    if [ -d "${src}" ]; then
        cp -a "${src}"/. "${PORTAGE_DIR}/${kind}"/
    elif [ -f "${src}" ]; then
        install -m 0644 "${src}" "${PORTAGE_DIR}/${kind}"
    else
        printf 'WARNING: no %s in /config\n' "${kind}" >&2
    fi
done

# PORTAGE_BINHOST points at PKGDIR even on a cold build, so the Packages
# index must exist before the first emerge or --getbinpkg fails to fetch it.
emaint binhost --fix || die "cannot initialise local binhost index"

# The chosen make.conf carries the container FEATURES removals
# (-ipc-sandbox -network-sandbox -pid-sandbox) and buildpkg/binpkg-multi-instance.
run_emerge --sync

if [ "${CACHE_HIT}" = 1 ]; then
    cache_src=/cache
    if [ ! -d "${cache_src}" ]; then
        die "CACHE_HIT=1 but no extracted cache at ${cache_src}"
    fi
    printf 'Restoring binpkgs for %s (%s)\n' "${CACHE_KEY:-unknown}" "${cache_src}"
    cp -a "${cache_src}"/. "${PKGDIR}"/
    emaint binhost --fix
fi
