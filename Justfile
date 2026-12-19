# Local convenience only. CI is defined in .github/workflows/*.yml.
# There is deliberately no Makefile: make.conf (build_files/config/make.conf.*) is the
# single source of truth for Gentoo build settings.

set shell := ["bash", "-euo", "pipefail", "-c"]

registry := "ghcr.io/huntedraven7/tanzanite"
versions := "build_files/config/versions.env"
default_image := env_var_or_default("IMAGE", "ghcr.io/huntedraven7/tanzanite/base-clang:testing")

default:
    @just --list

# Shared cell builder: variant, toolchain, Containerfile path.
[private]
build-cell variant toolchain containerfile:
    #!/usr/bin/env bash
    set -euo pipefail
    set -a
    source {{ versions }}
    set +a

    export CACHE_DIR="${PWD}/.cache/tanzanite"
    export CACHE_BINPKGS_DIR="${PWD}/build_files/cache"
    mkdir -p "$CACHE_BINPKGS_DIR"

    key="$(bash scripts/cache-key.sh "{{ variant }}" "{{ toolchain }}")"
    hit=0
    if CACHE_KEY="$key" bash scripts/cache.sh check "{{ variant }}" "{{ toolchain }}"; then
      hit=1
      echo "Using cached binpkgs for {{ variant }}-{{ toolchain }}"
      bash scripts/cache.sh pull "{{ variant }}" "{{ toolchain }}"
    fi

    base_arg=()
    case "{{ variant }}" in
      desktop) base_arg=(--build-arg "BASE_IMAGE={{ registry }}/base-{{ toolchain }}:latest") ;;
      desktop-nvidia) base_arg=(--build-arg "BASE_IMAGE={{ registry }}/desktop-{{ toolchain }}:latest") ;;
    esac

    podman build \
      --file "{{ containerfile }}" \
      --build-arg "STAGE3_BASE=${STAGE3_BASE}" \
      --build-arg "TOOLCHAIN={{ toolchain }}" \
      --build-arg "VARIANT={{ variant }}" \
      --build-arg "CACHE_KEY=${key}" \
      --build-arg "CACHE_HIT=${hit}" \
      "${base_arg[@]}" \
      --tag "{{ registry }}/{{ variant }}-{{ toolchain }}:local" \
      .
    echo "Built {{ registry }}/{{ variant }}-{{ toolchain }}:local"

build-base:
    just build-cell base clang build_files/images/Containerfile.base

build-desktop:
    just build-cell desktop clang build_files/images/Containerfile.desktop

build-nvidia:
    just build-cell desktop-nvidia clang build_files/images/Containerfile.nvidia

build-base-gcc:
    just build-cell base gcc build_files/images/Containerfile.base

build-desktop-gcc:
    just build-cell desktop gcc build_files/images/Containerfile.desktop

build-nvidia-gcc:
    just build-cell desktop-nvidia gcc build_files/images/Containerfile.nvidia

# All three cells with the GCC fallback (no LTO/PGO).
build-gcc:
    just build-cell base gcc build_files/images/Containerfile.base
    just build-cell desktop gcc build_files/images/Containerfile.desktop
    just build-cell desktop-nvidia gcc build_files/images/Containerfile.nvidia

cache-status variant="base" toolchain="clang":
    #!/usr/bin/env bash
    set -euo pipefail
    export CACHE_DIR="${PWD}/.cache/tanzanite"
    key="$(bash scripts/cache-key.sh "{{ variant }}" "{{ toolchain }}")"
    ref="$(CACHE_KEY="$key" bash scripts/cache.sh ref "{{ variant }}" "{{ toolchain }}")"
    echo "ref: ${ref}"
    if CACHE_KEY="$key" bash scripts/cache.sh check "{{ variant }}" "{{ toolchain }}"; then
      echo "status: HIT"
    else
      echo "status: MISS"
    fi

# Build and upload the archive for every missing cell.
cache-warm:
    #!/usr/bin/env bash
    set -euo pipefail
    export CACHE_DIR="${PWD}/.cache/tanzanite"
    export CACHE_BINPKGS_DIR="${PWD}/build_files/cache"
    mkdir -p "$CACHE_BINPKGS_DIR"
    for cell in base-clang base-gcc desktop-clang desktop-gcc desktop-nvidia-clang desktop-nvidia-gcc; do
      variant="${cell%-*}"
      toolchain="${cell##*-}"
      case "$variant" in
        base) containerfile="build_files/images/Containerfile.base" ;;
        desktop) containerfile="build_files/images/Containerfile.desktop" ;;
        desktop-nvidia) containerfile="build_files/images/Containerfile.nvidia" ;;
      esac
      key="$(bash scripts/cache-key.sh "$variant" "$toolchain")"
      if CACHE_KEY="$key" bash scripts/cache.sh check "$variant" "$toolchain"; then
        echo "${cell}: already warm"
        continue
      fi
      echo "${cell}: cold, building"
      just build-cell "$variant" "$toolchain" "$containerfile"
      CACHE_KEY="$key" bash scripts/cache.sh push "$variant" "$toolchain"
    done

# Usage: just verify IMAGE=ghcr.io/huntedraven7/tanzanite/base-clang:testing
verify image=default_image:
    #!/usr/bin/env bash
    set -euo pipefail
    bash scripts/verify.sh "{{ image }}"

# DESTRUCTIVE: install the chosen image to a whole disk, with composefs.
install-disk device="/dev/nvme0n1" image=default_image:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "WARNING: {{ device }} will be wiped" >&2
    sudo podman run --rm --privileged --pid=host \
      -v /dev:/dev \
      -v /run:/run \
      -v /var/lib/containers:/var/lib/containers \
      --security-opt label=type:unconfined_t \
      "{{ image }}" \
      bootc install to-disk --wipe --composefs-backend --generic-image "{{ device }}"

# Syntax checks only: no builds, no network, no registry access.
check:
    #!/usr/bin/env bash
    set -euo pipefail
    for file in .github/workflows/*.yml; do
      python3 -c 'import sys, yaml; yaml.safe_load(open(sys.argv[1], encoding="utf-8"))' "$file"
    done
    for file in scripts/*.sh build_files/scripts/*.sh; do
      bash -n "$file"
    done
    # Validate the package manifest contract: no network, no new dependencies.
    # List every section so a missing key, bad TOML or unset placeholder fails.
    for section in base toolchain.clang toolchain.gcc common \
                   selinux.base selinux.policy bootc desktop nvidia; do
      PACKAGES_TOML="build_files/config/packages.toml" \
        VERSIONS_FILE="build_files/config/versions.env" \
        build_files/scripts/pkg-list.sh "$section" >/dev/null
    done
    echo "syntax OK"
