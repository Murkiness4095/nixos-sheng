{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  dbus,
  zstd,
}:

stdenv.mkDerivation rec {
  pname = "braun";
  version = "2026.12.18.r18";

  src = fetchurl {
    url = "https://packages.denialwm.org/phone/aarch64/braun-${version}-1-aarch64.pkg.tar.zst";
    hash = "sha256-vnh2EKKzbt/hugZaFrjQshw8MNMhowFAORoWb9Fo3Qw=";
  };

  dontUnpack = true;
  dontAutoPatchelf = true;
  dontPatchELF = true;
  dontStrip = true;

  nativeBuildInputs = [
    autoPatchelfHook
    zstd
  ];
  buildInputs = [
    dbus
    stdenv.cc.cc.lib
  ];

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    zstd -dc "$src" | tar -x -C "$out" --strip-components=1 usr

    substituteInPlace \
      "$out/lib/systemd/system/braun.service" \
      "$out/share/dbus-1/system-services/org.braun.service" \
      --replace-fail /usr/bin/braun "$out/bin/braun"
    runHook postInstall
  '';

  postFixup = ''
    autoPatchelf "$out/bin"
  '';

  meta = {
    description = "Denial phone camera D-Bus service (org.braun.Camera1)";
    homepage = "https://github.com/denialwm";
    license = lib.licenses.mit;
    platforms = [ "aarch64-linux" ];
  };
}
