{
  lib,
  fetchFromGitHub,
  makeRustPlatform,
  rustToolchain,
  cmake,
  desktop-file-utils,
  versionCheckHook,
  alsa-lib,
  bubblewrap,
  ffmpeg-headless,
  glib,
  libGL,
  libpulseaudio,
  libxcb,
  libxkbcommon,
  pam,
  pipewire,
  vulkan-loader,
  wayland,
  webkitgtk_4_1,
  xdg-dbus-proxy,
  xdg-utils,
  zenity,
}:

let
  source = lib.importJSON ./source.json;

  rustPlatform = makeRustPlatform {
    cargo = rustToolchain;
    rustc = rustToolchain;
  };

  # Opened with dlopen, so nothing in the binary names them.
  runtimeLibraries = [
    alsa-lib
    libGL
    libpulseaudio
    libxcb
    libxkbcommon
    # `tern remote` logins
    pam
    # screen sharing on Wayland
    pipewire
    vulkan-loader
    wayland
    # browser blocks; nixpkgs lacks WPE WebKit, which Tern prefers
    webkitgtk_4_1
  ];

  # Programs Tern runs. git, ssh and systemd's tools come from the user's PATH.
  helpers = [
    # WebKit's sandbox, off when either is missing
    bubblewrap
    xdg-dbus-proxy
    # H.264, HEVC and VP9 playback and thumbnails
    ffmpeg-headless
    # gsettings, for GNOME's clock format
    glib
    xdg-utils
    # message boxes, and file pickers without a portal
    zenity
  ];
in
rustPlatform.buildRustPackage {
  pname = "tern";
  inherit (source) version cargoHash;

  src = fetchFromGitHub {
    owner = "stencil-hq";
    repo = "tern";
    inherit (source) rev hash;
  };

  patches = [
    ./patches/managed-settings.patch
    ./patches/nix-store.patch
    ./patches/pane-scopes.patch
    ./patches/crash-reports.patch
    ./patches/ghidra-runtime.patch
  ];

  nativeBuildInputs = [
    cmake
    desktop-file-utils
  ];

  # Only wasmtime's and Opus's build scripts run CMake.
  dontUseCmakeConfigure = true;

  # Like upstream, link the bundled SQLite, Oniguruma, zstd and Opus.
  dontCargoUseSystemLibs = true;

  # The flags of upstream's tools/build/package-tern.sh.
  buildType = "ci";
  buildNoDefaultFeatures = true;
  buildFeatures = [
    "tern/luau-jit"
    "tern/devtools"
  ];
  cargoBuildFlags = [
    "--package=tern"
    "--bin=tern"
    "--locked"
  ];
  auditable = false;

  env = {
    # .cargo/config.toml turns it on for every profile.
    CARGO_INCREMENTAL = 0;
    # Stripped anyway, and rustc needs more than 13 GB of memory even without it.
    CARGO_PROFILE_CI_DEBUG = "false";
    TERN_BUILD_COMMIT = source.rev;
    # Read by nix-store.patch.
    TERN_HELPER_PATH = lib.makeBinPath helpers;
    TERN_VERSION = source.version;
  };

  # The tests download fixtures from upstream's CDN.
  doCheck = false;

  # Tern leaves desktop integration to the package when it runs from the store,
  # so take the entries and icons it would write to a home.
  postInstall = ''
    install -Dm644 -t $out/share/doc/tern LICENSE THIRD-PARTY-NOTICES.txt

    HOME=$TMPDIR/home $out/bin/tern register
    share=$TMPDIR/home/.local/share

    for entry in $share/applications/*.desktop; do
      substituteInPlace "$entry" --replace-fail "\"$out/bin/tern\"" tern
      desktop-file-validate "$entry"
    done
    substituteInPlace $share/xfce4/helpers/*.desktop --replace-fail "'$out/bin/tern'" tern

    cp -r $share/{applications,icons,xfce4} $out/share
  '';

  stripAllList = [ "bin" ];

  # After fixupPhase, which drops runpath entries that no linked library needs.
  postFixup = ''
    patchelf --add-rpath ${lib.makeLibraryPath runtimeLibraries}:/run/opengl-driver/lib $out/bin/tern
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];

  meta = {
    description = "Rust-native terminal workspace from Stencil";
    homepage = "https://stencil.so/tern";
    changelog = "https://github.com/stencil-hq/tern/releases/tag/v${source.version}";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "tern";
  };
}
