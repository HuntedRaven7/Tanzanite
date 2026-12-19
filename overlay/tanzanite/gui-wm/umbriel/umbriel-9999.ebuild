# Copyright 1999-2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit git-r3 meson shell-completion toolchain-funcs

DESCRIPTION="A Wayland compositor built on wlroots"
HOMEPAGE="
	https://github.com/noctalia-dev/umbriel
	https://docs.noctalia.dev/umbriel/
"

EGIT_REPO_URI="https://github.com/noctalia-dev/umbriel.git"
EGIT_BRANCH="main"
# Pinned main HEAD. Ebuilds cannot source ../versions.env, so this literal
# must stay in sync with UMBRIEL_COMMIT in build_files/config/versions.env.
EGIT_COMMIT="34c6ef0820ada24ad8127f545ea5168ee01b6edc"
# meson.build runs git describe --tags; avoid a shallow clone lacking tags.
EGIT_MIN_CLONE_TYPE="single"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64"
IUSE="jemalloc lcms2 screencast systemd test"
RESTRICT="!test? ( test )"

# meson.eclass defaults to "plain", but the datadir is compiled into the
# compositor, so packaging must use release with the final /usr prefix.
EMESON_BUILDTYPE=release

COMMON_DEPEND="
	>=dev-cpp/tomlplusplus-3.4
	>=dev-libs/libei-1.3
	>=dev-libs/libinput-1.29:=
	>=dev-libs/wayland-1.24
	>=gui-libs/wlroots-0.20.1:0.20[drm,libinput,session,X]
	>=media-libs/libdisplay-info-0.3:=
	media-libs/libglvnd
	media-libs/mesa[egl(+),gles2(+)]
	virtual/libudev:=
	x11-libs/cairo
	>=x11-libs/libdrm-2.4.129
	x11-libs/libxcb:=
	>=x11-libs/libxkbcommon-1.10:=
	x11-libs/xcb-util
	x11-libs/xcb-util-wm
	x11-libs/pango
	>=x11-libs/pixman-0.43
	jemalloc? ( dev-libs/jemalloc:= )
	lcms2? ( media-libs/lcms:2 )
"
DEPEND="
	${COMMON_DEPEND}
	dev-cpp/nlohmann_json
	>=dev-libs/wayland-protocols-1.47
"
RDEPEND="
	${COMMON_DEPEND}
	x11-base/xwayland
	x11-misc/xkeyboard-config
	systemd? ( >=sys-apps/systemd-243 )
	screencast? ( sys-apps/xdg-desktop-portal-umbriel )
"
BDEPEND="
	>=dev-build/meson-1.3
	dev-build/ninja
	dev-util/wayland-scanner
	virtual/pkgconfig
"

pkg_pretend() {
	[[ ${MERGE_TYPE} == binary ]] && return
	if ! tc-is-clang && tc-is-gcc && [[ $(gcc-major-version) -lt 14 ]]; then
		die "Umbriel needs GCC >= 14 (or Clang) for its C++23 library usage"
	fi
}

src_configure() {
	local emesonargs=(
		-Dharness=disabled
		-Dtracy=disabled
		-Dinit=$(usex systemd systemd none)
		$(meson_feature jemalloc)
		$(meson_feature lcms2)
		$(meson_feature test tests)
	)
	meson_src_configure
}

src_install() {
	meson_src_install

	# Upstream only generates shell completions on demand; packagers do it.
	local umbriel="${ED}/usr/bin/umbriel"
	"${umbriel}" completions bash > "${T}/umbriel" || die
	"${umbriel}" completions zsh > "${T}/_umbriel" || die
	"${umbriel}" completions fish > "${T}/umbriel.fish" || die
	newbashcomp "${T}/umbriel" umbriel
	dozshcomp "${T}/_umbriel"
	dofishcomp "${T}/umbriel.fish"
}
