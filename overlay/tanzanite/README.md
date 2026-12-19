# Tanzanite local Gentoo repository

This repository supplies the Tanzanite profile and the packages that are not
available at the pinned versions in the main Gentoo tree or GURU.

## Profile

`profiles/tanzanite` inherits
`default/linux/amd64/23.0/hardened/selinux/systemd` using the `gentoo:` prefix
(enabled by `metadata/layout.conf`) and adds the desktop USE flags required by
Umbriel WC and the Quickshell shell. It also selects the `~amd64` testing
keyword. Register this directory in `/etc/portage/repos.conf/` and use
`eselect profile set tanzanite:tanzanite`.

## Pinning

- `gui-wm/umbriel-9999` uses git-r3 and pins the exact Umbriel `main` commit
  in `EGIT_COMMIT`. It must match `UMBRIEL_COMMIT` in
  `build_files/config/versions.env`; Renovate's custom regex manager can move
  that digest.
- `app-accessibility/voxtype-1.3.2` builds the stable `v1.3.2` tarball and
  matches `VOXTYPE_VERSION` in `build_files/config/versions.env`. No model is
  downloaded or baked in; the user runs `voxtype setup --download` after install.
- Quickshell itself comes from GURU at `QUICKSHELL_VERSION`.
