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
    assert c.services.pipewire.enable && c.services.pipewire.pulse.enable;
    assert c.services.pipewire.wireplumber.enable && c.security.rtkit.enable;
    assert c.programs.firefox.enable;
    assert builtins.elem "firefox" browsers;
    assert !(builtins.elem "epiphany" browsers);
    assert c.networking.hostName == name;
    assert c.sheng.rootfs.partlabel == root;
    {
      inherit user browsers;
      hostname = c.networking.hostName;
      root = c.sheng.rootfs.partlabel;
    };
in
{
  singleKde = check "sheng-kde" "userdata";
  singleGnome = check "sheng-gnome" "userdata";
  singleDenial = check "sheng-denial" "userdata";
  dualKde = check "sheng-dual-kde" "linux";
  dualGnome = check "sheng-dual-gnome" "linux";
  dualDenial = check "sheng-dual-denial" "linux";
  singleEfiKde = check "sheng-efi-install-kde" "userdata";
  singleEfiGnome = check "sheng-efi-install-gnome" "userdata";
  singleEfiDenial = check "sheng-efi-install-denial" "userdata";
  dualEfiKde = check "sheng-dual-efi-install-kde" "linux";
  dualEfiGnome = check "sheng-dual-efi-install-gnome" "linux";
  dualEfiDenial = check "sheng-dual-efi-install-denial" "linux";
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
    # Denial reads orientation from org.steinerd; the bridge republishes
    # iio-sensor-proxy under that name.
    assert builtins.elem "multi-user.target" c.systemd.services.steinerd-bridge.wantedBy;
    assert builtins.elem "iio-sensor-proxy.service" c.systemd.services.steinerd-bridge.wants;
    assert c.systemd.services.steinerd-bridge.serviceConfig.Restart == "on-failure";
    assert
      builtins.match ".*/bin/steinerd-bridge" c.systemd.services.steinerd-bridge.serviceConfig.ExecStart
      != null;
    assert builtins.any (package: (package.name or "") == "org.steinerd.conf") c.services.dbus.packages;
    true;
  customUser =
    let
      c =
        (flake.nixosConfigurations.sheng-dual-kde.extendModules {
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
