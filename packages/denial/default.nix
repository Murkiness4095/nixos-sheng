# Denial 0.7.6 from upstream's release bundles plus a compositor built here.
#
# The prebuilt Flutter shell and engine are the upstream Arch packages, as on
# nix-packages: ARM AOT is not packaged yet. The compositor is native Rust and
# is built against this flake's nixpkgs, so it uses the same Wayland stack as
# the rest of the image.
{
  lib,
  pkgs,
  src,
}:

let
  version = "0.7.12";
  system = pkgs.stdenv.hostPlatform.system;
  # Flake inputs reach modules as context-carrying strings; lib.fileset wants
  # a real path.
  srcPath =
    if builtins.isPath src then src else /. + builtins.unsafeDiscardStringContext (toString src);
  assets = {
    x86_64-linux = {
      arch = "x86_64";
      shell = "sha256-mnt37qEI+LLeMmNJqucnzxq9KPF8o89pH+qaQdvkPU4=";
      engine = "sha256-iuN+7U8z9WffN/58P0U5HlG4qr9UDHgTv/TxIPlq3Z0=";
    };
    aarch64-linux = {
      arch = "aarch64";
      shell = "sha256-A9iQLD2Q+oOSWNo1prCTvTsURc8s9njpTDcclZkZx8E=";
      engine = "sha256-46zU9vyE+Nr9mPKKz0NN7NEMKSir6poawtTrOUiWV6s=";
    };
  };
in
if !(builtins.hasAttr system assets) then
  throw "Denial is only packaged for ${lib.concatStringsSep ", " (builtins.attrNames assets)}"
else
  let
    asset = assets.${system};
    release =
      name: sha256:
      pkgs.fetchurl {
        url = "https://github.com/denialwm/denial/releases/download/v${version}/${name}-1-${asset.arch}.pkg.tar.zst";
        inherit sha256;
      };
    shell = release "denial-${version}" asset.shell;
    engine = release "denial-flutter-engine-1.${version}" asset.engine;
    compositor =
      (pkgs.callPackage (srcPath + "/nix/compositor.nix") {
        src = lib.fileset.toSource {
          root = srcPath;
          fileset = lib.fileset.unions (
            map (name: srcPath + "/${name}") [
              "compositor"
              "protocol"
              "packaging/arch/denial-portals.conf"
              "packaging/arch/denial.portal"
              "packages/denial_flutter_sdk/assets/cursors/bibata_modern_ice"
            ]
          );
        };
        inherit version;
        buildIdentity = version;
      }).overrideAttrs
        (old: {
          meta = old.meta // {
            platforms = builtins.attrNames assets;
          };
        });
  in
  pkgs.stdenvNoCC.mkDerivation {
    pname = "denial";
    inherit version;
    srcs = [
      shell
      engine
    ];
    sourceRoot = ".";
    nativeBuildInputs = with pkgs; [
      autoPatchelfHook
      makeWrapper
      zstd
    ];
    buildInputs = with pkgs; [
      fontconfig
      glib
      libglvnd
      libxkbcommon
      polkit
      stdenv.cc.cc.lib
      wayland
    ];

    # Reuse the matching upstream application bundles until ARM AOT is
    # packaged, and install the compositor and native helpers built above.
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -a usr/. "$out/"
      cp -a etc "$out/"
      for program in deniald denialctl denial-portal; do
        install -m755 ${compositor}/bin/"$program" "$out/bin/$program"
      done
      substituteInPlace "$out/lib/systemd/system-sleep/denial-suspend-mode" \
        --replace-fail 'command -v loginctl' 'test -x ${pkgs.systemd}/bin/loginctl' \
        --replace-fail 'loginctl list-sessions' '${pkgs.systemd}/bin/loginctl list-sessions' \
        --replace-fail 'loginctl show-session' '${pkgs.systemd}/bin/loginctl show-session' \
        --replace-fail 'loginctl show-user' '${pkgs.systemd}/bin/loginctl show-user' \
        --replace-fail "sed 's/\[//g; s/\]//g'" "${pkgs.gnused}/bin/sed 's/\[//g; s/\]//g'" \
        --replace-fail 'logger -t denial-suspend-mode' '${pkgs.util-linux}/bin/logger -t denial-suspend-mode'
      rm "$out/bin/denial-settings"
      ln -s ../lib/denial-apps/settings "$out/bin/denial-settings"
      for file in \
        "$out/share/wayland-sessions/denial.desktop" \
        "$out/share/dbus-1/services/org.freedesktop.impl.portal.desktop.denial.service" \
        "$out/lib/systemd/user/"*.service \
        "$out/lib/systemd/system/denial-protect@.service" \
        "$out/share/applications/"*.desktop; do
        substituteInPlace "$file" --replace-quiet /usr/bin/ "$out/bin/" \
          --replace-quiet /usr/lib/denial-apps/ "$out/lib/denial-apps/" \
          --replace-quiet /usr/lib/denial/ "$out/lib/denial/"
      done
      wrapProgram "$out/bin/denial-portal" \
        --add-flags "--dialog $out/lib/denial-apps/polkit"
      for application in settings polkit; do
        wrapProgram "$out/lib/denial-apps/$application" \
          --prefix LD_LIBRARY_PATH : ${
            lib.makeLibraryPath [
              pkgs.fontconfig
              pkgs.vulkan-loader
              pkgs.wayland
            ]
          }
      done
      wrapProgram "$out/bin/denial-session" \
        --prefix PATH : ${
          lib.makeBinPath [
            pkgs.coreutils
            pkgs.systemd
            pkgs.xwayland
          ]
        }${
          lib.optionalString (system == "aarch64-linux") (
            " "
            + ''
              --run '
                # Flutter Vulkan crashes in Turnip on Xiaomi sheng during startup.
                if [[ -r /proc/device-tree/compatible && ! -v DENIAL_NO_VULKAN ]]; then
                  while IFS= read -r -d "" compatible; do
                    if [[ "$compatible" == xiaomi,sheng ]]; then
                      export DENIAL_NO_VULKAN=1
                      break
                    fi
                  done < /proc/device-tree/compatible
                fi
              '
            ''
          )
        }
      runHook postInstall
    '';

    dontStrip = true;
    dontPatchELF = true;
    dontAutoPatchelf = true;
    passthru = {
      providedSessions = [ "denial" ];
      nixosModule = srcPath + "/nix/module.nix";
    };
    postFixup = ''
      autoPatchelf "$out/lib/denial" "$out/lib/denial-apps"
    '';
    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      test -x "$out/bin/deniald"
      test -x "$out/bin/denial-settings"
      test -x "$out/bin/denial-polkit-agent"
      "$out/bin/denial-portal" --help
      test -s "$out/lib/denial/flutter/lib/libflutter_engine.so"
      test -s "$out/lib/denial/flutter/lib/libapp.so"
      test -s "$out/lib/denial/flutter/data/icudtl.dat"
      runHook postInstallCheck
    '';
    meta = {
      description = "Flutter-native Wayland compositor";
      homepage = "https://github.com/denialwm/denial";
      license = lib.licenses.gpl3Plus;
      sourceProvenance = with lib.sourceTypes; [
        fromSource
        binaryNativeCode
      ];
      mainProgram = "denial-session";
      maintainers = [ ];
      platforms = builtins.attrNames assets;
    };
  }
