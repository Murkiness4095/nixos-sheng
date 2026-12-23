{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  zstd,
  alsa-lib,
  at-spi2-atk,
  cairo,
  cups,
  dbus,
  ffmpeg,
  fontconfig,
  freetype,
  glib,
  gtk3,
  libGL,
  libdrm,
  libgbm,
  libX11,
  libXcomposite,
  libXdamage,
  libXfixes,
  libXrandr,
  libXtst,
  libxcb,
  libxkbcommon,
  mesa,
  nspr,
  nss,
  pango,
  pipewire,
  vulkan-loader,
  wayland,
  src,
  manifest,
}:
let
  archive =
    name:
    let
      package = manifest.packages.${name};
    in
    fetchurl {
      name = package.file;
      url = "${manifest.repository}/${package.file}";
      hash = package.hash;
    };
  archives = map archive (builtins.attrNames manifest.packages);
in
stdenv.mkDerivation {
  pname = "denial-apps";
  version = manifest.version;
  srcs = archives;
  dontUnpack = true;

  nativeBuildInputs = [
    autoPatchelfHook
    zstd
  ];
  buildInputs = [
    alsa-lib
    at-spi2-atk
    cairo
    cups
    dbus
    ffmpeg
    fontconfig
    freetype
    glib
    gtk3
    libGL
    libdrm
    libgbm
    libX11
    libXcomposite
    libXdamage
    libXfixes
    libXrandr
    libXtst
    libxcb
    libxkbcommon
    mesa
    nspr
    nss
    pango
    pipewire
    stdenv.cc.cc.lib
    vulkan-loader
    wayland
  ];
  runtimeDependencies = [
    libX11
    libdrm
    libgbm
    libGL
    libxcb
    libxkbcommon
    mesa
    vulkan-loader
    wayland
  ];

  dontAutoPatchelf = true;
  dontPatchELF = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    for archive in $srcs; do
      stage="$TMPDIR/$(basename "$archive" .pkg.tar.zst)"
      mkdir -p "$stage"
      zstd -dc "$archive" | tar -x -C "$stage"
      cp -a "$stage/usr/." "$out/"
    done

    for desktop in "$out/share/applications/"*.desktop; do
      substituteInPlace "$desktop" \
        --replace-fail /usr/lib/denial-apps/ "$out/lib/denial-apps/"
    done
    for unit in "$out/lib/systemd/"{system,user}/*.service; do
      if [ -f "$unit" ]; then
        substituteInPlace "$unit" \
          --replace-fail /usr/lib/denial-apps/ "$out/lib/denial-apps/"
      fi
    done
    if grep -REn --include='*.desktop' --include='*.service' \
      /usr/lib/denial-apps/ "$out/share/applications" "$out/lib/systemd"; then
      echo "error: unrewritten /usr/lib references above" >&2
      exit 1
    fi
    runHook postInstall
  '';

  postFixup = ''
    autoPatchelf "$out/lib/denial-apps"
  '';

  passthru.sourceCommit = src.rev or null;
  meta = {
    description = "Official native Denial applications";
    homepage = "https://github.com/denialwm/denial-apps";
    license = lib.licenses.gpl3Plus;
    platforms = [ "aarch64-linux" ];
  };
}
