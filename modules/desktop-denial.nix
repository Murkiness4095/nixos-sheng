# Sheng-specific defaults for the upstream Denial module.
#
# `programs.denial.enable` stays the switch: this module adds no option of its
# own. This is a session, not a greeter: Denial ships a session entry and its
# own lock screen, and its NixOS module deliberately leaves the display manager
# to the host.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkMerge [
    (lib.mkIf config.programs.denial.enable {
      # denial-session sources /etc/denial/session.conf when it exists. Upstream's
      # packaged copy is comments only, so this is the whole machine configuration.
      environment.etc."denial/session.conf".text = lib.mkAfter ''
        DENIAL_SHELL_PROFILE=mobile
      '';

      services.libinput.enable = lib.mkDefault true;

      # The tablet panel is not a DDC monitor; do not grant I2C access for it.
      programs.denial.ddc.enable = lib.mkDefault false;

      # Denial runs its own shell and rejects Noctalia's virtual-keyboard
      # request by design; keep Noctalia for other sessions and its greeter.
      systemd.user.services.noctalia =
        lib.mkIf (lib.attrByPath [ "programs" "noctalia" "enable" ] false config) {
          unitConfig.ConditionEnvironment = lib.mkDefault "!XDG_CURRENT_DESKTOP=Denial";
        };

      # The compositor owns graphical-session.target. A standalone agent must
      # not re-create it on restart after logout (which starts Droidloom too early).
      systemd.user.services.polkit-soteria =
        lib.mkIf (lib.attrByPath [ "security" "soteria" "enable" ] false config) {
          wants = lib.mkForce [ ];
          partOf = [ "graphical-session.target" ];
          unitConfig = {
            Requisite = "graphical-session.target";
            # Denial registers its own polkit agent.
            ConditionEnvironment = "!XDG_CURRENT_DESKTOP=Denial";
          };
        };
    })

    # Image auto-login. Denial has no display manager of its own, so greetd
    # starts the session and tuigreet is the fallback after it exits. A host
    # with its own greeter leaves autoLogin off and keeps that greeter.
    (lib.mkIf (config.programs.denial.enable && config.services.displayManager.autoLogin.enable) {
      services.greetd = {
        enable = lib.mkDefault true;
        settings = {
          default_session = {
            command = "${pkgs.tuigreet}/bin/tuigreet --time --remember";
            user = "greeter";
          };
          initial_session = {
            command = "${config.programs.denial.package}/bin/denial-session --start-locked";
            user = config.services.displayManager.autoLogin.user;
          };
        };
      };
    })
  ];
}
