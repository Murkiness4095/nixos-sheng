# Evaluated by both image workflows against their checked-out Git flake.
{ flake }:
let
  check =
    name: root:
    let
      host = flake.nixosConfigurations.${name};
      c = host.config;
      user = c.services.displayManager.autoLogin.user;
      browsers = builtins.filter (
        name:
        builtins.elem name [
          "firefox"
          "epiphany"
        ]
      ) (builtins.map (p: p.pname or p.name) c.environment.systemPackages);
    in
    assert c.services.displayManager.autoLogin.enable;
    assert user != "root";
    assert user == (import ../image-settings.nix).userName;
    assert c.users.users.${user}.isNormalUser;
    assert c.users.users.${user}.initialPassword == "sheng";
    assert c.services.pipewire.enable && c.services.pipewire.pulse.enable;
    assert c.services.pipewire.wireplumber.enable && c.security.rtkit.enable;
    assert c.programs.firefox.enable;
    assert builtins.elem "firefox" browsers;
    assert !(builtins.elem "epiphany" browsers);
    assert c.programs.droidloom.enable;
    assert c.networking.hostName == name;
    assert c.sheng.rootfs.partlabel == root;
    {
      inherit user browsers;
      hostname = c.networking.hostName;
      root = c.sheng.rootfs.partlabel;
    };
in
{
  singleDenial = check "sheng-denial" "userdata";
  dualDenial = check "sheng-dual-denial" "linux";
  singleDenialGapps = check "sheng-denial-gapps" "userdata";
  dualDenialGapps = check "sheng-dual-denial-gapps" "linux";
  singleEfiDenial = check "sheng-efi-install-denial" "userdata";
  dualEfiDenial = check "sheng-dual-efi-install-denial" "linux";
  singleEfiDenialGapps = check "sheng-efi-install-denial-gapps" "userdata";
  dualEfiDenialGapps = check "sheng-dual-efi-install-denial-gapps" "linux";
  denialDroidloom =
    let
      plain = flake.nixosConfigurations.sheng-denial.config;
      gapps = flake.nixosConfigurations.sheng-denial-gapps.config;
    in
    assert plain.programs.droidloom.enable;
    assert !plain.programs.droidloom.gapps;
    assert gapps.programs.droidloom.enable;
    assert gapps.programs.droidloom.gapps;
    true;
  denialMobile =
    let
      c = flake.nixosConfigurations.sheng-denial.config;
    in
    assert c.environment.etc."denial/session.conf".text == "DENIAL_SHELL_PROFILE=mobile\n";
    assert c.programs.denial.enable;
    assert !c.services.displayManager.sddm.enable;
    assert
      c.services.greetd.settings.initial_session.command
      == "${c.programs.denial.package}/bin/denial-session --start-locked";
    assert c.services.greetd.settings.initial_session.user == (import ../image-settings.nix).userName;
    # Denial 0.7.4 reads orientation from iio-sensor-proxy when steinerd is
    # absent. sheng must use that native fallback, not a private shim.
    assert builtins.compareVersions c.programs.denial.package.version "0.7.4" >= 0;
    assert !(c.systemd.services ? steinerd-bridge);
    assert
      !(builtins.any (package: (package.name or "") == "org.steinerd.conf") c.services.dbus.packages);
    assert builtins.elem "multi-user.target" c.systemd.services.iio-sensor-proxy.wantedBy;
    true;
  customUser =
    let
      c =
        (flake.nixosConfigurations.sheng-dual-denial.extendModules {
          modules = [ { sheng.desktop.userName = "tablet"; } ];
        }).config;
    in
    assert c.services.displayManager.autoLogin.user == "tablet";
    assert c.users.users.tablet.isNormalUser;
    assert !(c.users.users ? nixos);
    assert c.sheng.rootfs.partlabel == "linux";
    true;
  cliUnchanged =
    assert !(flake.nixosConfigurations.sheng.config.users.users ? nixos);
    assert !(flake.nixosConfigurations.sheng-dual.config.users.users ? nixos);
    assert !flake.nixosConfigurations.sheng.config.programs.firefox.enable;
    assert !flake.nixosConfigurations.sheng-dual.config.programs.firefox.enable;
    true;
}
