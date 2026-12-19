# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit systemd

DESCRIPTION="Local push-to-talk voice-to-text daemon for Wayland/X11"
HOMEPAGE="
	https://voxtype.io
	https://github.com/peteonrails/voxtype
"

# Stable signed tag v1.3.2 (commit 7e856650c75f0a04ca3218be4c3562c85c61fa69).
SRC_URI="https://github.com/peteonrails/voxtype/archive/refs/tags/v${PV}.tar.gz -> ${P}.tar.gz"
S="${WORKDIR}/voxtype-${PV}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64"
IUSE="gguf gtk4 native onnx quickshell vulkan"

BDEPEND="
	dev-lang/rust
	dev-util/cmake
	sys-devel/clang
	virtual/pkgconfig
"
DEPEND="${BDEPEND}"
RDEPEND="
	media-libs/alsa-lib
	|| ( media-video/pipewire media-sound/pulseaudio )
	gui-apps/wl-clipboard
	gtk4? ( x11-libs/gtk4 gui-libs/gtk4-layer-shell )
	onnx? ( app-ml/onnxruntime )
	quickshell? ( gui-apps/quickshell gui-apps/wtype )
"

# build.rs stamps the version with a git SHA when it finds a repository in
# any parent directory; the release tarball has none, so cap the search.
tanzanite_cargo_env() {
	export GIT_CEILING_DIRECTORIES="${WORKDIR}"
}

src_prepare() {
	default
	tanzanite_cargo_env
	cargo fetch --locked --target "$(rustc -vV | sed -n 's/^host: //p')" || die
}

src_compile() {
	tanzanite_cargo_env

	local -a bins=(
		--bin voxtype
		--bin voxtype-osd
		--bin voxtype-osd-quickshell
		--bin voxtype-audio-bridge
	)
	# GGUF engines are the supported configuration; ONNX/Vulkan and the GTK4
	# and native OSDs are opt-in for users who enable those USE flags.
	local -a features=( gguf cohere-gguf parakeet-gguf )

	use onnx && features+=(
		parakeet-load-dynamic moonshine sensevoice paraformer
		dolphin omnilingual cohere ml-diarization
	)
	use vulkan && features+=( gpu-vulkan )
	use gtk4 && { features+=( osd-gtk4 ); bins+=( --bin voxtype-osd-gtk4 ); }
	use native && { features+=( osd-native ); bins+=( --bin voxtype-osd-native ); }

	cargo build --frozen --release "${bins[@]}" \
		--features "$(IFS=,; echo "${features[*]}")" || die
	cargo build --frozen --release -p voxtype-gguf-worker || die
}

src_install() {
	exeinto /usr/bin
	doexe target/release/voxtype \
		target/release/voxtype-osd \
		target/release/voxtype-osd-quickshell \
		target/release/voxtype-audio-bridge
	use gtk4 && doexe target/release/voxtype-osd-gtk4
	use native && doexe target/release/voxtype-osd-native

	exeinto /usr/lib/voxtype
	doexe target/release/voxtype-gguf-worker

	insinto /etc/voxtype
	doins config/default.toml

	insinto /usr/share/voxtype
	doins -r quickshell

	systemd_douserunit packaging/systemd/voxtype.service
	einstalldocs
}

pkg_postinst() {
	elog "Tanzanite ships no speech model: nothing is downloaded at build time."
	elog "As the desktop user, run 'voxtype setup --download' once, then"
	elog "'systemctl --user enable --now voxtype.service'."
	elog "With Umbriel, bind 'voxtype record start/stop' in the compositor and"
	elog "set [hotkey] enabled=false to avoid the evdev input-group requirement."
}
