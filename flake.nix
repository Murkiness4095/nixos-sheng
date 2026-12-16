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

    # Denial packages and its NixOS module, shared with the owner's package
    # repository. This is the tip of its updates/denial branch, which carries
    # Denial 0.7.3 until it lands on main. Follows our nixpkgs so its
    # dependencies use one revision.
    nix-packages = {
      url = "github:Murkiness4095/nix-packages/edb0f604fc42e3f5a129f410a86432af0796aa70";
      inputs.nixpkgs.follows = "nixpkgs";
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
      nix-packages,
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

      efiInstall = base: name: extraModules: base.extendModules {
        modules = [
          ./modules/efi-install-image.nix
          ({ lib, ... }: { networking.hostName = lib.mkForce name; })
        ] ++ extraModules;
      };
      efiDesktopInstall = base: name: desktopModule: efiInstall base name [
        ./modules/desktop-image.nix
        desktopModule
      ];

      denialModules = [
        ./modules/desktop-image.nix
        self.nixosModules.denial
        { programs.denial.enable = true; }
      ];

      efiGenerationsOverlays = [ (import ./modules/systemd-boot-mixed-generations.nix) ];
      efiGenerationsModule = { lib, pkgs, ... }: {
        # The kernel already has CONFIG_EFI_STUB=y. Advertise it to systemd-boot.
        boot.kernelPackages = lib.mkForce (pkgs.linuxPackagesFor (pkgs.shengKernel // {
          features = (pkgs.shengKernel.features or { }) // { efiBootStub = true; };
        }));
        boot.loader.systemd-boot.enable = true;
        boot.initrd.enable = true;
        boot.loader.systemd-boot.installDeviceTree = true;
        boot.loader.efi.canTouchEfiVariables = false;
        boot.loader.efi.efiSysMountPoint = "/efi";
        fileSystems."/efi" = {
          device = "/dev/disk/by-partlabel/sheng-esp";
          fsType = "vfat";
          options = [ "umask=0077" "nofail" ];
        };
        assertions = [ {
          assertion = pkgs.shengKernel.config.isYes "EFI_STUB";
          message = "The sheng EFI test kernel must enable CONFIG_EFI_STUB.";
        } ];
      };
      shengEfiDenial = self.lib.shengSystem {
        inherit nixpkgs;
        overlays = efiGenerationsOverlays;
        modules = [ efiGenerationsModule ];
      };
      shengDualEfiDenial = shengEfiDenial.extendModules {
        modules = [ { sheng.rootfs.partlabel = "linux"; } ];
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
      shengKde = self.lib.shengSystem {
        inherit nixpkgs;
        modules = [
          { networking.hostName = "sheng-kde"; }
          ./modules/desktop-image.nix
          ./modules/desktop-kde.nix
        ];
      };

      shengGnome = self.lib.shengSystem {
        inherit nixpkgs;
        modules = [
          { networking.hostName = "sheng-gnome"; }
          ./modules/desktop-image.nix
          ./modules/desktop-gnome.nix
        ];
      };

      shengDualKde = self.lib.shengSystem {
        inherit nixpkgs;
        modules = [
          {
            sheng.rootfs.partlabel = "linux";
            networking.hostName = "sheng-dual-kde";
          }
          ./modules/desktop-image.nix
          ./modules/desktop-kde.nix
        ];
      };

      shengDualGnome = self.lib.shengSystem {
        inherit nixpkgs;
        modules = [
          {
            sheng.rootfs.partlabel = "linux";
            networking.hostName = "sheng-dual-gnome";
          }
          ./modules/desktop-image.nix
          ./modules/desktop-gnome.nix
        ];
      };

      shengDenial = self.lib.shengSystem {
        inherit nixpkgs;
        modules = [ { networking.hostName = "sheng-denial"; } ] ++ denialModules;
      };

      shengDualDenial = self.lib.shengSystem {
        inherit nixpkgs;
        modules = [
          {
            sheng.rootfs.partlabel = "linux";
            networking.hostName = "sheng-dual-denial";
          }
        ] ++ denialModules;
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
        denial = { pkgs, ... }: {
          imports = [
            nix-packages.nixosModules.denial
            ./modules/desktop-denial.nix
          ];
          programs.denial.package = nix-packages.packages.${pkgs.stdenv.hostPlatform.system}.denial;
        };
      };

      overlays.default = import ./overlay.nix;

      nixosConfigurations.sheng = sheng;
      nixosConfigurations.sheng-efi-generations = self.lib.shengSystem {
        overlays = efiGenerationsOverlays;
        inherit nixpkgs;
        modules = [ efiGenerationsModule ];
      };
      nixosConfigurations.sheng-dual-efi-generations = self.nixosConfigurations.sheng-efi-generations.extendModules {
        modules = [ {
          sheng.rootfs.partlabel = "linux";
          networking.hostName = "sheng-dual";
        } ];
      };
      nixosConfigurations.sheng-efi-tmpfs = self.nixosConfigurations.sheng-efi-generations.extendModules {
        modules = [ { sheng.rootfs.tmpfsRoot.enable = true; } ];
      };
      nixosConfigurations.sheng-dual-efi-tmpfs = self.nixosConfigurations.sheng-dual-efi-generations.extendModules {
        modules = [ { sheng.rootfs.tmpfsRoot.enable = true; } ];
      };
      nixosConfigurations.sheng-efi-install = efiInstall self.nixosConfigurations.sheng-efi-generations "sheng-efi-install" [ (ttyAccount ttyUser) ];
      nixosConfigurations.sheng-dual-efi-install = efiInstall self.nixosConfigurations.sheng-dual-efi-generations "sheng-dual-efi-install" [ (ttyAccount ttyUser) ];
      nixosConfigurations.sheng-efi-install-kde = efiDesktopInstall self.nixosConfigurations.sheng-efi-generations "sheng-efi-install-kde" ./modules/desktop-kde.nix;
      nixosConfigurations.sheng-efi-install-gnome = efiDesktopInstall self.nixosConfigurations.sheng-efi-generations "sheng-efi-install-gnome" ./modules/desktop-gnome.nix;
      nixosConfigurations.sheng-dual-efi-install-kde = efiDesktopInstall self.nixosConfigurations.sheng-dual-efi-generations "sheng-dual-efi-install-kde" ./modules/desktop-kde.nix;
      nixosConfigurations.sheng-dual-efi-install-gnome = efiDesktopInstall self.nixosConfigurations.sheng-dual-efi-generations "sheng-dual-efi-install-gnome" ./modules/desktop-gnome.nix;
      nixosConfigurations.sheng-efi-install-denial = efiInstall shengEfiDenial "sheng-efi-install-denial" denialModules;
      nixosConfigurations.sheng-dual-efi-install-denial = efiInstall shengDualEfiDenial "sheng-dual-efi-install-denial" denialModules;
      nixosConfigurations.sheng-efi-tty = self.lib.shengSystem {
        inherit nixpkgs;
        modules = [ (ttyAccount "nixos") ];
      };
      nixosConfigurations.sheng-dual = shengDual;
      nixosConfigurations.sheng-kde = shengKde;
      nixosConfigurations.sheng-gnome = shengGnome;
      nixosConfigurations.sheng-dual-kde = shengDualKde;
      nixosConfigurations.sheng-dual-gnome = shengDualGnome;
      nixosConfigurations.sheng-denial = shengDenial;
      nixosConfigurations.sheng-dual-denial = shengDualDenial;
      # Opt-in stage-1 validation target. The normal image outputs retain
      # their known-good direct ext4 boot until hardware validation completes.
      nixosConfigurations.sheng-dual-initrd = self.lib.shengSystem {
        inherit nixpkgs;
        modules = [
          {
            sheng.rootfs.partlabel = "linux";
            networking.hostName = "sheng-dual";
            boot.initrd.enable = true;
          }
        ];
      };

      checks = forHosts (hostPkgs: nixpkgs.lib.optionalAttrs hostPkgs.stdenv.hostPlatform.isLinux {
        systemd-boot-generations = hostPkgs.testers.runNixOSTest (import ./tests/systemd-boot-generations.nix);
      });

      packages = forHosts (
        hostPkgs:
        mkScripts hostPkgs
        // nixpkgs.lib.optionalAttrs (hostPkgs.stdenv.hostPlatform.system == target) (
          {
            default = sheng.config.system.build.shengImage;

            nixos = sheng.config.system.build.shengImage;
            nixos-dual = shengDual.config.system.build.shengImage;
            nixos-kde = shengKde.config.system.build.shengImage;
            nixos-gnome = shengGnome.config.system.build.shengImage;
            nixos-dual-kde = shengDualKde.config.system.build.shengImage;
            nixos-dual-gnome = shengDualGnome.config.system.build.shengImage;
            nixos-denial = shengDenial.config.system.build.shengImage;
            nixos-dual-denial = shengDualDenial.config.system.build.shengImage;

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
          }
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
