# Sheng defaults on top of Denial's upstream NixOS module.
#
# The upstream module comes from the pinned Denial source in flake.nix; this
# file only adds what sheng needs and keeps the options we do not support from
# being selected silently.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  useFcitx =
    pkgs.stdenv.hostPlatform.isAarch64
    && config.programs.denial.enable
    && config.i18n.inputMethod.enable
    && config.i18n.inputMethod.type == "fcitx5";
in
{
  programs.denial.package = lib.mkDefault pkgs.denial;

  # Denial Settings reads the battery and the power profiles from these two.
  services.upower.enable = lib.mkIf config.programs.denial.enable (lib.mkDefault true);
  services.power-profiles-daemon.enable =
    lib.mkIf config.programs.denial.enable (lib.mkDefault true);

  # Denial 0.7.5 reads orientation from iio-sensor-proxy when steinerd is not
  # on the bus. sheng's firmware stack provides and starts that service; do
  # not add a private steinerd shim in front of it.
  environment.etc."denial/session.conf".text = lib.mkIf useFcitx (
    lib.mkAfter ''
      export GTK_IM_MODULE=fcitx
      export QT_IM_MODULE=fcitx
      export XMODIFIERS=@im=fcitx
    ''
  );

  systemd.user.services.fcitx5 = lib.mkIf useFcitx {
    description = "Fcitx5 input method for Denial";
    wantedBy = [ "denial-session.target" ];
    partOf = [ "denial-session.target" ];
    serviceConfig = {
      ExecStart = "${config.i18n.inputMethod.package}/bin/fcitx5";
      Restart = "on-failure";
    };
  };

  assertions = lib.optionals config.programs.denial.enable [
    {
      assertion = !config.programs.denial.engine.buildFromSource;
      message = "The sheng Denial package uses the release Flutter engine.";
    }
    {
      assertion = !config.programs.denial.plugins.enable;
      message = "The sheng Denial package does not yet provide the plugin manager.";
    }
  ];
}
