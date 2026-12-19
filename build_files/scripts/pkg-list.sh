#!/bin/bash
# Print one package atom per line for a section of packages.toml.
# Version placeholders are expanded from versions.env when it is readable.

set -euo pipefail

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
    printf 'Usage: %s <section> [key]\n' "${0##*/}" >&2
    exit 2
fi

section=$1
key=${2:-packages}

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
packages_toml=${PACKAGES_TOML:-/config/packages.toml}
versions_file=${VERSIONS_FILE:-/config/versions.env}

if [ ! -r "${packages_toml}" ]; then
    printf 'pkg-list: cannot read packages file: %s\n' "${packages_toml}" >&2
    exit 1
fi

if [ -r "${versions_file}" ]; then
    # shellcheck source=/dev/null
    . "${versions_file}"
fi

placeholder_re='\$\{([A-Za-z_][A-Za-z0-9_]*)\}'

expand_atom() {
    local atom=$1 name token value
    while [[ ${atom} =~ $placeholder_re ]]; do
        name=${BASH_REMATCH[1]}
        if [[ ! -v $name ]]; then
            printf 'pkg-list: placeholder ${%s} is unset (%s)\n' "${name}" "${versions_file}" >&2
            return 1
        fi
        token='${'"${name}"'}'
        value=${!name}
        atom=${atom//"${token}"/"${value}"}
    done
    printf '%s\n' "${atom}"
}

atoms=$(awk -v section="${section}" -v key="${key}" -f "${script_dir}/pkg-list.awk" "${packages_toml}")

while IFS= read -r atom; do
    [ -n "${atom}" ] || continue
    expand_atom "${atom}"
done <<<"${atoms}"
