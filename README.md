# Tanzanite

Modular Gentoo-testing **bootc/systemd** images built on stock GitHub-hosted
`ubuntu-24.04` runners and published to GHCR. The three image cells are
reproducible per variant with a single Clang/LLVM toolchain, use an OCI binpkg
cache instead of recompiling the world on every run, and are signed both
keylessly and with a published key. GCC is installed in every image as a
per-package fallback compiler, not as a separate image cell.

## Architecture

```
  triggers                         reusable workflow                      outputs
  --------                         ------------------                      -------
  push / PR / schedule  ----\
  workflow_dispatch       ---->  .github/workflows/build.yml
  cache.yml (warm)        ----/      |
                                     +-- prepare: expand 3 cells
                                     |     (base-clang, desktop-clang,
                                     |      desktop-nvidia-clang)
                                     |
                                     +-- cache-key.sh  -> 64-hex key
                                     |     cache.sh check/pull
                                     |     actions/cache: distfiles + ccache
                                     |
                                     +-- podman build (repo-root context)
                                     |     -f build_files/images/Containerfile.<variant>
                                     |     --mount=type=bind,source=build_files/config,dst=/config
                                     |     --mount=type=bind,source=build_files/scripts,dst=/build
                                     |     --mount=type=bind,source=build_files/cache,dst=/cache
                                     |     --mount=type=tmpfs,dst=/tmp
                                     |     ARGs: STAGE3_BASE TOOLCHAIN VARIANT
                                     |           CACHE_KEY CACHE_HIT BASE_IMAGE
                                     |
                                     +-- podman push  -> :candidate  -> digest
                                     |     sign.sh (keyless OIDC + keyed)
                                     |     verify.sh
                                     |
                                     +-- skopeo copy  -> :testing
                                     |                 -> :testing-YYYYMMDD
                                     |     sign.sh + verify.sh again
                                     |
                                     +-- cache.sh push (non-fatal)

  cache.yml (daily) --> cache-ready.sh --> missing cells --> build.yml(cache_warm=true)
  promote.yml (dispatch) --> testing digest --> :stable, :stable-YYYYMMDD
                                           --> sign.sh + verify.sh
```

Each of the three cells is a separate runner job: `base-clang`,
`desktop-clang` and `desktop-nvidia-clang`. The `TOOLCHAIN` build arg is always
`clang`; GCC is a fallback inside each image, never a separate image cell.
Fork PRs build but never push, sign, or promote. README-only pushes and PRs
do not build.

## Locked decisions

| Area | Decision | Rationale |
| --- | --- | --- |
| Host | Public repo, standard GitHub `ubuntu-24.04` runners only | No self-hosted runners; reproducible baseline |
| Target CPU | AMD Ryzen 7 5800X, `-march=znver3` | Native codegen for the deploy host |
| Gentoo branch | `ACCEPT_KEYWORDS="~amd64"` (testing) | Current packages with hardened SELinux |
| Profile | `default/linux/amd64/23.0/hardened/selinux/systemd` | Hardened, SELinux, systemd-native |
| SELinux | Enforcing plus `/.autorelabel` on first boot | Correct labels after image composition |
| Kernel | `sys-kernel/gentoo-kernel-bin` | Deterministic, signed upstream binaries |
| Image toolchain | Clang/LLVM only, with `USE="lto pgo"`, `-flto=thin`, `lld`, `compiler-rt[profile,orc]`; `TOOLCHAIN=clang` for all three cells | Whole-program optimization with profile data, one final config per variant |
| GCC fallback | GCC installed in every image with LTO/PGO disabled by `/etc/portage/env/compiler-gcc` and `/etc/portage/env/nolto.conf`, selected per atom in `/etc/portage/package.env/00-tanzanite` | Recovery path when LLVM tooling breaks without separate GCC images |
| Bootstrap config | `make.conf.bootstrap` (formerly `make.conf.gcc`) is temporary bootstrap configuration used only until Clang exists; `make.conf` is the final configuration | Keeps one final toolchain while still bootstrapping safely |
| Variants | `base`; `desktop` (Umbriel at `34c6ef0820ada24ad8127f545ea5168ee01b6edc`, Quickshell `0.3.2`, voxtype `1.3.2` gguf-only with no bundled model); `desktop-nvidia` (open kernel modules) | Small base plus two opt-in desktops |
| Cache | GHCR OCI binpkg blobs with deterministic keys, plus `actions/cache` distfiles/ccache; daily readiness check and per-build skip | Fast rebuilds without external infrastructure |
| Signing | Keyless cosign OIDC **and** keyed cosign (`cosign.pub` published); promote only after signing | Both verifiable identity and offline verification |
| Channels | `candidate` → `testing` (+ dated) → `stable` (+ dated) | Immutable dated tags, moving channel heads |
| Configuration | Per-machine `build_files/config/make.conf.*` is the central artifact for build settings; installed package lists live in `build_files/config/packages.toml`; **no Makefile** | One source of truth each for Gentoo build settings and package atoms (Justfile is convenience only) |

## Layout

```
.github/workflows/build.yml      reusable three-cell build, cache, sign, promote-to-testing
.github/workflows/cache.yml      daily readiness check + cache-warm calls
.github/workflows/promote.yml    dispatch-driven testing -> stable promotion
.github/renovate.json5           actions/docker digest pins + custom version managers
build_files/images/              Containerfile.base/desktop/nvidia (declarative
                                 wrappers around the numbered scripts)
build_files/scripts/             in-image build steps (stage3-fetch.sh,
                                 00-portage ... 90-cleanup, 50-desktop.sh,
                                 60-nvidia.sh), pkg-list.sh + pkg-list.awk parser
build_files/config/              versions.env, make.conf (final) and
                                 make.conf.bootstrap (temporary bootstrap),
                                 00-functions helper, package.use/,
                                 package.env/, packages.toml
build_files/cache/               extracted binpkg staging for the bind mount (.gitkeep)
overlay/tanzanite/               local ebuilds (Umbriel, voxtype, Quickshell shell bits)
scripts/                         CI/host tools: cache-key.sh, cache.sh, cache-ready.sh,
                                 sign.sh, verify.sh (never copied into an image)
system_files/                    files copied into the image (SELinux autorelabel, etc.)
cosign.pub                       published keyed-verification public key
secrets/cosign.key               private key, gitignored, injected as COSIGN_PRIVATE_KEY
Justfile                         local recipes (no Makefile)
```

The Containerfiles are declarative wrappers around the numbered scripts: each
`RUN` only declares mounts and invokes scripts, with no inline package atoms,
version pins or shell chains. They bind-mount `build_files/config`,
`build_files/scripts` and `build_files/cache` at `/config`, `/build` and
`/cache`, and mount a tmpfs at `/tmp`; they no longer copy build inputs into
the image. `build_files/scripts`
is invoked as `/build`, with `build_files/config/00-functions` sourced by every
build step for `die`, `run_emerge`, `load_pkgs` and `script_cleanup`. Only
`system_files/` is copied into the image (at `/system_files/`) and `overlay/`
is copied to `/var/db/repos/tanzanite/`. The build args remain `STAGE3_BASE`,
`BUILD_HELPER`, `TOOLCHAIN`, `VARIANT`, `CACHE_KEY`, `CACHE_HIT`,
`BOOTC_VERSION` and `BASE_IMAGE`.

There are no GCC image cells. `make.conf` configures Clang for the final
image; `make.conf.bootstrap` is only the temporary bootstrap configuration
used until Clang is available. For atoms that need the recovery path,
`/etc/portage/env/compiler-gcc` and `/etc/portage/env/nolto.conf` disable
LTO/PGO, and the atom selection lives in
`/etc/portage/package.env/00-tanzanite`.

## Package manifest

`build_files/config/packages.toml` is the single source of truth for the
packages installed into every image. Build scripts and Containerfiles consume
atom lists from it rather than declaring packages themselves. Each section holds a
`packages = [ ... ]` array of Portage atoms:

| Section | Purpose |
| --- | --- |
| `[base]` | Explicit packages added after `@world` in `20-world.sh` |
| `[toolchain.clang]` | Clang/LLVM toolchain packages (LTO/PGO) |
| `[common]` | Common packages always installed (GCC remains available as the package.env fallback) |
| `[selinux.base]` | `selinux-base`, installed with `FEATURES=-selinux` |
| `[selinux.policy]` | SELinux policy packages, installed with `-selinux -sesandbox` |
| `[bootc]` | ostree, dracut, kernel, rust, curl, git, make |
| `[desktop]` | Quickshell, voxtype, Umbriel, Xwayland, portals, polkit, fonts, terminal |
| `[nvidia]` | NVIDIA open kernel modules and userspace |

Atoms may contain the `${VOXTYPE_VERSION}` and `${QUICKSHELL_VERSION}`
placeholders, which are expanded from `build_files/config/versions.env` at read
time so the Renovate version rules there remain authoritative. Other pins
(`UMBRIEL_COMMIT`, `STAGE3_BASE`, `BOOTC_VERSION`) stay in
`build_files/config/versions.env`.

The GCC fallback is a per-package Portage setting, not a toolchain section:
the `[common]` atoms include GCC, while
`/etc/portage/package.env/00-tanzanite` assigns `compiler-gcc` and `nolto.conf`
to the atoms that must build without LLVM LTO/PGO.

The reader is `build_files/scripts/pkg-list.sh <section> [key]` (key defaults to
`packages`); it prints one atom per line on stdout. In the image it is invoked
as `/build/pkg-list.sh` and reads
`${PACKAGES_TOML:-/config/packages.toml}`, sources
`${VERSIONS_FILE:-/config/versions.env}` when present, and uses
`build_files/scripts/pkg-list.awk` to parse only this constrained TOML subset
(section headers, `key = [ ... ]` arrays of quoted strings, `#` comments). A
missing section/key or an unset placeholder fails loudly. No Python or `tomlq`
is involved.

`just check` validates this manifest locally without network access.

## Local quickstart

Prerequisites: `podman` (BuildKit/buildah with `RUN --mount=type=bind`), `just`,
`cosign`, `jq`, and `oras`.

```bash
just build-base          # base-clang
just build-desktop       # desktop-clang (Umbriel + Quickshell + voxtype)
just build-nvidia        # desktop-nvidia-clang
just cache-status base clang
just verify IMAGE=ghcr.io/huntedraven7/tanzanite/base-clang:testing
```

Install a signed image to a whole disk (DESTRUCTIVE; the target device is wiped):

```bash
IMAGE=ghcr.io/huntedraven7/tanzanite/base-clang:testing \
  just install-disk /dev/nvme0n1
```

`just check` runs syntax-only checks (YAML parse, `bash -n` over
`scripts/*.sh` and `build_files/scripts/*.sh`, and a
`build_files/config/packages.toml`/`pkg-list.sh` structure check that lists
every contract section); it never builds, contacts a registry, or boots an image.

Key material is local-only:

```bash
COSIGN_PASSWORD= cosign generate-key-pair
# mv cosign.pub ./cosign.pub ; mv cosign.key secrets/cosign.key
# chmod 0644 cosign.pub ; chmod 0600 secrets/cosign.key
```

`secrets/` is gitignored. In CI the private key is supplied as the
`COSIGN_PRIVATE_KEY` repository secret (and `COSIGN_PASSWORD` if encrypted).

## Cache protocol

- `scripts/cache-key.sh <variant> <toolchain>` prints a **64-hex** key on stdout;
  for the three published cells `<toolchain>` is always `clang`.
- Blob ref: `ghcr.io/huntedraven7/tanzanite/cache-<variant>-<toolchain>:<key>`,
  plus a `:latest` alias. The blob is a zstd tar of `/var/cache/binpkgs`.
- `scripts/cache.sh ref|check|pull|push [variant] [toolchain]`:
  - `ref` prints the full OCI ref;
  - `check` is silent, exit `0` = hit, `1` = miss;
  - `pull` restores the tar into `CACHE_BINPKGS_DIR` (CI stages it in
    `build_files/cache/`, which the Containerfiles bind-mount at `/cache`);
  - `push` tars that same directory back to GHCR.
- `CACHE_DIR` controls archive/sidecar storage, `CACHE_KEY` overrides the
  computed key, `CACHE_BINPKGS_DIR` overrides the extracted binpkg root.
- Registry outages are warnings (exit `0`) unless `STRICT_CACHE=1`; an
  integrity mismatch is always fatal. Retries use `CACHE_RETRY_ATTEMPTS` and
  `CACHE_RETRY_DELAY`.
- HTTP-visible inputs are additionally cached by `actions/cache` under
  `~/.cache/distfiles` and `~/.cache/ccache`, keyed by runner OS/arch,
  variant, toolchain and the deterministic cache key.
- `scripts/cache-ready.sh` probes all three cells and emits `missing_count`,
  `missing`, `missing_list` and `missing_json` to `$GITHUB_OUTPUT` when run in
  a step. `cache.yml` uses `missing_json` as its warm matrix and commits no
  files.

## Signing and verification

Every pushed digest is signed keylessly via GitHub OIDC, and also with the
keyed identity when `COSIGN_PRIVATE_KEY` is available. `scripts/sign.sh` and
`scripts/verify.sh` wrap those operations; keyless identity is bound to
`^https://github\.com/HuntedRaven7/Tanzanite/\.github/workflows/`.

Keyless verification (GitHub-identity bound):

```bash
cosign verify \
  --certificate-identity-regexp '^https://github\.com/HuntedRaven7/Tanzanite/\.github/workflows/' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  ghcr.io/huntedraven7/tanzanite/base-clang:testing
```

Keyed verification with the published public key:

```bash
cosign verify --key cosign.pub \
  ghcr.io/huntedraven7/tanzanite/base-clang@sha256:<digest>
```

Both at once via the repository helper:

```bash
just verify IMAGE=ghcr.io/huntedraven7/tanzanite/desktop-clang:testing
```

## Channel and tag model

| Tag | Meaning | Who writes it |
| --- | --- | --- |
| `candidate` | Output of the current build, signed before promotion | `build.yml` |
| `testing` | Moving head of promoted, signed builds | `build.yml` |
| `testing-YYYYMMDD` | Immutable daily snapshot | `build.yml` |
| `stable` | Moving head chosen from `testing` | `promote.yml` |
| `stable-YYYYMMDD` | Immutable stable snapshot | `promote.yml` |

`promote.yml` resolves the `testing` digest with `skopeo inspect` and fails
closed if that tag is absent; `skopeo copy` then creates the channel tags, and
both are signed and verified before the workflow succeeds. Cross-variant
dependency tags (`base-clang:latest`, `desktop-clang:latest`) are
passed explicitly as `BASE_IMAGE` by CI and local recipes.

## Renovate behavior

Enabled managers: `github-actions`, `dockerfile`, `regex`.

- Custom regex manager tracks the 40-hex `EGIT_COMMIT` pin in
  `overlay/tanzanite/gui-wm/umbriel/umbriel-9999.ebuild` using the `git-refs`
  datasource for `noctalia-dev/umbriel`, resolving the current `main` ref.
- Custom regex managers track `VOXTYPE_VERSION` and `QUICKSHELL_VERSION` in
  `build_files/config/versions.env` using `github-releases`
  (`peteonrails/voxtype`, `quickshell-mirror/quickshell`).
- GitHub Actions SHA bumps and Dockerfile digest bumps are grouped and
  auto-merged as pin updates.
- The rolling `current-stage3-*` URL is explicitly ignored (it is not a
  versionable artifact).
- Schedule: weekdays 02:00–05:00 UTC; at most 5 open PRs and 2 per hour.

## Validation limits

This repository was authored without a real Gentoo boot build. No full
stage3 emerge, kernel build, bootc image boot, SELinux relabel, or GitHub
runner execution was performed here. The cosign keypair was generated locally
with `COSIGN_PASSWORD= cosign generate-key-pair`; publish the private key to
`COSIGN_PRIVATE_KEY` only through the GitHub secrets UI. YAML/schema validity
and end-to-end CI behavior must be confirmed by the orchestrator and by real
workflow runs.
