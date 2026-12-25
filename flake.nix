{
  description = "NixOS and U-Boot for the Xiaomi Pad 6S Pro 12.4 (sheng, SM8550)";

  # Lets a device rebuild pull kernel and Denial closures from the project
  # cache without configuring substituters by hand first.
  nixConfig = {
    extra-substituters = [ "https://nixos-sheng.cachix.org" ];
    extra-trusted-public-keys = [
      "nixos-sheng.cachix.org-1:sZk2C+LKVnPSRyGGprFft8ZFXUF07Hr/XiQFOyOp+yY="
    ];
  };

  inputs = {
    u-boot-efi-internal-src = {
      url = "github:Murkiness4095/u-boot/adabd4b4365cdf2c3b3dde63c4aca390d610b56c";
      flake = false;
    };
    u-boot-efi-src = {
      url = "github:Murkiness4095/u-boot/5d7445dfb0551aec8a3e2ad23367cabe5695351a";
      flake = false;
    };
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    # Denial's own tree: its NixOS module, compositor sources and packaging
    # helpers. The tablet pulls the release Flutter bundles from GitHub; see
    # packages/denial/default.nix.
    denial-src = {
      # Bumped by scripts/update-denial-source (scheduled CI proposes the PR);
      # flake.lock pins the exact commit.
      url = "github:denialwm/denial/v0.7.12";
      flake = false;
    };
    denial-apps-src = {
      # Bumped by scripts/update-denial-apps (scheduled CI proposes the PR);
      # the published ARM64 packages are built from this exact commit.
      url = "github:denialwm/denial-apps/8ddbc4a2837b63fd9d6f862a7705cdcc6db5cc54";
      flake = false;
    };

    # Not a flake; buildUBoot just needs the tree. Override to iterate
    # without pushing: nix build .#u-boot --override-input u-boot-src ../u-boot
    u-boot-src = {
      url = "github:Murkiness4095/u-boot/xiaomi-sheng";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      u-boot-src,
      u-boot-efi-src,
      u-boot-efi-internal-src,
      denial-src,
      denial-apps-src,
    }:
    let
      # Building for this on anything else needs a remote builder.
      target = "aarch64-linux";

      hostSystems = [
        "aarch64-darwin"
        "x86_64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];

      forHosts = f: nixpkgs.lib.genAttrs hostSystems (s: f nixpkgs.legacyPackages.${s});

      pkgs = import nixpkgs {
        system = target;
        overlays = [ (import ./overlay.nix) ];
        config.allowUnfree = true;
      };

      ttyAccount = name: { lib, ... }: {
        config = lib.mkIf (name != "root") {
          users.users.${name}.isNormalUser = true;
          services.getty.autologinUser = lib.mkForce name;
        };
      };
      ttyUser = (import ./image-settings.nix).ttyUserName or "root";

      efiInstall =
        base: name: extraModules:
        base.extendModules {
          modules = [
            ./modules/efi-install-image.nix
            ({ lib, ... }: { networking.hostName = lib.mkForce name; })
          ]
          ++ extraModules;
        };
      # GApps is the only difference between Denial image variants.
      denialModules = gapps: [
        ./modules/desktop-image.nix
        self.nixosModules.denial
        self.nixosModules.droidloom
        {
          programs.denial.enable = true;
          programs.droidloom = {
            enable = true;
            inherit gapps;
          };
        }
      ];

      mkDenialSystem =
        {
          hostName,
          partlabel ? "userdata",
          gapps ? false,
        }:
        self.lib.shengSystem {
          inherit nixpkgs;
          modules = [
            {
              networking.hostName = hostName;
              sheng.rootfs.partlabel = partlabel;
            }
          ]
          ++ denialModules gapps;
        };

      efiGenerationsOverlays = [ (import ./modules/systemd-boot-mixed-generations.nix) ];
      efiGenerationsModule = { lib, pkgs, ... }: {
        # The kernel already has CONFIG_EFI_STUB=y. Advertise it to systemd-boot.
        boot.kernelPackages = lib.mkForce (
          pkgs.linuxPackagesFor (
            pkgs.shengKernel
            // {
              features = (pkgs.shengKernel.features or { }) // {
                efiBootStub = true;
              };
            }
          )
        );
        boot.loader.systemd-boot.enable = true;
        boot.initrd.enable = true;
        boot.loader.systemd-boot.installDeviceTree = true;
        boot.loader.efi.canTouchEfiVariables = false;
        boot.loader.efi.efiSysMountPoint = "/efi";
        fileSystems."/efi" = {
          device = "/dev/disk/by-partlabel/sheng-esp";
          fsType = "vfat";
          options = [
            "umask=0077"
            "nofail"
          ];
        };
        assertions = [
          {
            assertion = pkgs.shengKernel.config.isYes "EFI_STUB";
            message = "The sheng EFI test kernel must enable CONFIG_EFI_STUB.";
          }
        ];
      };
      shengEfiDenial = self.lib.shengSystem {
        inherit nixpkgs;
        overlays = efiGenerationsOverlays;
        modules = [ efiGenerationsModule ];
      };

      # EFI install images extend the matching EFI generation system.
      mkDenialEfiInstall =
        {
          name,
          partlabel ? "userdata",
          gapps ? false,
        }:
        efiInstall shengEfiDenial name (denialModules gapps ++ [ { sheng.rootfs.partlabel = partlabel; } ]);

      # Keys are suffixes: nixosConfigurations gain a sheng- prefix and the
      # image packages a nixos- prefix.
      denialImages = {
        denial = mkDenialSystem { hostName = "sheng-denial"; };
        dual-denial = mkDenialSystem {
          hostName = "sheng-dual-denial";
          partlabel = "linux";
        };
        denial-gapps = mkDenialSystem {
          hostName = "sheng-denial-gapps";
          gapps = true;
        };
        dual-denial-gapps = mkDenialSystem {
          hostName = "sheng-dual-denial-gapps";
          partlabel = "linux";
          gapps = true;
        };
      };
      denialEfiInstalls = {
        efi-install-denial = mkDenialEfiInstall { name = "sheng-efi-install-denial"; };
        dual-efi-install-denial = mkDenialEfiInstall {
          name = "sheng-dual-efi-install-denial";
          partlabel = "linux";
        };
        efi-install-denial-gapps = mkDenialEfiInstall {
          name = "sheng-efi-install-denial-gapps";
          gapps = true;
        };
        dual-efi-install-denial-gapps = mkDenialEfiInstall {
          name = "sheng-dual-efi-install-denial-gapps";
          partlabel = "linux";
          gapps = true;
        };
      };

      sheng = self.lib.shengSystem {
        inherit nixpkgs;
        modules = [ (ttyAccount ttyUser) ];
      };

      shengDual = self.lib.shengSystem {
        inherit nixpkgs;
        modules = [
          (ttyAccount ttyUser)
          {
            sheng.rootfs.partlabel = "linux";
            # nixos-rebuild --flake /etc/nixos selects this configuration by
            # hostname, rather than the single-system `sheng` configuration.
            networking.hostName = "sheng-dual";
          }
        ];
      };
      mkScripts =
        hostPkgs:
        let
          mk =
            name: runtimeInputs:
            hostPkgs.writeShellApplication {
              inherit name runtimeInputs;
              text = builtins.readFile (./scripts + "/${name}");
            };
          find-sheng = mk "find-sheng" [
            hostPkgs.coreutils
            hostPkgs.openssh
            hostPkgs.netcat
          ];

          mkPython =
            name: runtimeInputs:
            hostPkgs.runCommand name
              {
                nativeBuildInputs = [
                  hostPkgs.python3
                  hostPkgs.makeWrapper
                ];
              }
              ''
                install -Dm755 ${./scripts}/${name} $out/bin/${name}
                patchShebangs $out/bin/${name}
                ${hostPkgs.lib.optionalString (runtimeInputs != [ ]) ''
                  wrapProgram $out/bin/${name} \
                    --prefix PATH : ${hostPkgs.lib.makeBinPath runtimeInputs}
                ''}
              '';

          # Its own derivation, so read-blackbox cannot find it as a sibling.
          exec = mkPython "exec" [ ];
        in
        {
          inherit find-sheng exec;

          read-blackbox = mkPython "read-blackbox" [ exec ];
          capture-linux-dpu = mkPython "capture-linux-dpu" [ exec ];

          soak = mk "soak" [
            hostPkgs.openssh
            hostPkgs.coreutils
            find-sheng
          ];

          sheng-mdss-status = mk "sheng-mdss-status" [
            hostPkgs.openssh
            hostPkgs.coreutils
            find-sheng
          ];

          builder = mk "builder" [
            hostPkgs.openssh
            hostPkgs.coreutils
          ];

          sheng-efi-migrate = mk "sheng-efi-migrate" [
            hostPkgs.coreutils
            hostPkgs.util-linux
          ];

          flash-uboot = mk "flash-uboot" [
            hostPkgs.openssh
            hostPkgs.coreutils
            find-sheng
          ];

          flash-rootfs = mk "flash-rootfs" [
            hostPkgs.android-tools
            hostPkgs.coreutils
          ];

          fastboot-flash = mk "fastboot-flash" [
            hostPkgs.android-tools
            hostPkgs.coreutils
            hostPkgs.gnugrep
          ];
        };
    in
    {
      lib = import ./lib { inherit self; };

      nixosModules = {
        default = ./modules;
        firmware = ./modules/firmware.nix;
        droidloom = ./packages/droidloom/module.nix;
        denial = {
          imports = [
            (denial-src + "/nix/module.nix")
            ./modules/denial.nix
            ./modules/desktop-denial.nix
          ];
          nixpkgs.overlays = [
            (final: prev: {
              denial = prev.callPackage ./packages/denial { src = denial-src; };
              denialApps = prev.callPackage ./packages/denial-apps {
                src = denial-apps-src;
                manifest = builtins.fromJSON (builtins.readFile ./packages/denial-apps/release.json);
              };
            })
          ];
        };
      };

      overlays.default = import ./overlay.nix;

      nixosConfigurations = {
        sheng = sheng;
        sheng-efi-generations = self.lib.shengSystem {
          overlays = efiGenerationsOverlays;
          inherit nixpkgs;
          modules = [ efiGenerationsModule ];
        };
        sheng-dual-efi-generations = self.nixosConfigurations.sheng-efi-generations.extendModules {
          modules = [
            {
              sheng.rootfs.partlabel = "linux";
              networking.hostName = "sheng-dual";
            }
          ];
        };
        sheng-efi-tmpfs = self.nixosConfigurations.sheng-efi-generations.extendModules {
          modules = [ { sheng.rootfs.tmpfsRoot.enable = true; } ];
        };
        sheng-dual-efi-tmpfs = self.nixosConfigurations.sheng-dual-efi-generations.extendModules {
          modules = [ { sheng.rootfs.tmpfsRoot.enable = true; } ];
        };
        sheng-efi-install = efiInstall self.nixosConfigurations.sheng-efi-generations "sheng-efi-install" [
          (ttyAccount ttyUser)
        ];
        sheng-dual-efi-install =
          efiInstall self.nixosConfigurations.sheng-dual-efi-generations "sheng-dual-efi-install"
            [ (ttyAccount ttyUser) ];
        sheng-efi-tty = self.lib.shengSystem {
          inherit nixpkgs;
          modules = [ (ttyAccount "nixos") ];
        };
        sheng-dual = shengDual;
        # Opt-in stage-1 validation target. The normal image outputs retain
        # their known-good direct ext4 boot until hardware validation completes.
        sheng-dual-initrd = self.lib.shengSystem {
          inherit nixpkgs;
          modules = [
            {
              sheng.rootfs.partlabel = "linux";
              networking.hostName = "sheng-dual";
              boot.initrd.enable = true;
            }
          ];
        };
      }
      // nixpkgs.lib.mapAttrs' (name: system: nixpkgs.lib.nameValuePair "sheng-${name}" system) (
        denialImages // denialEfiInstalls
      );

      checks = forHosts (
        hostPkgs:
        nixpkgs.lib.optionalAttrs hostPkgs.stdenv.hostPlatform.isLinux {
          systemd-boot-generations = hostPkgs.testers.runNixOSTest (
            import ./tests/systemd-boot-generations.nix
          );
        }
      );

      packages = forHosts (
        hostPkgs:
        mkScripts hostPkgs
        // nixpkgs.lib.optionalAttrs (hostPkgs.stdenv.hostPlatform.system == target) (
          {
            default = sheng.config.system.build.shengImage;

            nixos = sheng.config.system.build.shengImage;
            nixos-dual = shengDual.config.system.build.shengImage;

            u-boot = pkgs.callPackage ./packages/u-boot {
              src = u-boot-src;
              version = u-boot-src.shortRev or "dirty";
            };

            u-boot-dual = pkgs.callPackage ./packages/u-boot {
              src = u-boot-src;
              version = u-boot-src.shortRev or "dirty";
              rootPartition = "linux";
            };

            u-boot-efi-probe-single = pkgs.callPackage ./packages/u-boot {
              src = u-boot-efi-src;
              version = u-boot-efi-src.shortRev;
              efiProbe = true;
            };

            u-boot-efi-auto-single = self.packages.${target}.u-boot-efi-probe-single.override {
              efiAutoBoot = true;
            };

            u-boot-efi-probe = pkgs.callPackage ./packages/u-boot {
              src = u-boot-efi-src;
              version = u-boot-efi-src.shortRev;
              rootPartition = "linux";
              efiProbe = true;
            };

            kernel = pkgs.shengKernel;
            u-boot-efi-internal-dual = self.packages.${target}.u-boot-efi-probe.override {
              src = u-boot-efi-internal-src;
              version = u-boot-efi-internal-src.shortRev;
              efiInternal = true;
            };
            u-boot-efi-internal-single = self.packages.${target}.u-boot-efi-internal-dual.override {
              rootPartition = "userdata";
            };
            u-boot-efi-internal-missing-esp = self.packages.${target}.u-boot-efi-internal-dual.override {
              efiEspLabel = "sheng-esp-absent";
            };
            mdss-test-module = pkgs.callPackage ./packages/kernel/mdss-test-module { };
            denial-apps = pkgs.callPackage ./packages/denial-apps {
              src = denial-apps-src;
              manifest = builtins.fromJSON (builtins.readFile ./packages/denial-apps/release.json);
            };
          }
          // nixpkgs.lib.mapAttrs' (
            name: system: nixpkgs.lib.nameValuePair "nixos-${name}" system.config.system.build.shengImage
          ) denialImages
          // pkgs.shengPackages
        )
      );

      apps = forHosts (
        hostPkgs:
        builtins.mapAttrs (_: script: {
          type = "app";
          program = nixpkgs.lib.getExe script;
        }) (mkScripts hostPkgs)
      );

      formatter = forHosts (hostPkgs: hostPkgs.nixfmt-rfc-style);
    };
}
