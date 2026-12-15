# Minimal but usable Denial image for sheng.
#
# Denial is a Flutter-native Wayland compositor with separate desktop and
# mobile shells. A tablet defaults to the touch-first mobile shell; remove the
# profile line below to get Denial's desktop shell instead.
{
  lib,
  ...
}:

{
  programs.denial.enable = true;

  # denial-session sources /etc/denial/session.conf when it exists. Upstream's
  # packaged copy is comments only, so this is the whole machine configuration.
  environment.etc."denial/session.conf".text = lib.mkAfter ''
    DENIAL_SHELL_PROFILE=mobile
  '';

  # A touch-first session needs a greeter that works without a keyboard.
  services.displayManager.sddm.enable = lib.mkDefault true;
  services.displayManager.sddm.wayland.enable = lib.mkDefault true;
  services.displayManager.defaultSession = lib.mkDefault "denial";

  services.libinput.enable = lib.mkDefault true;

  # The tablet panel is not a DDC monitor; do not grant I2C access for it.
  programs.denial.ddc.enable = lib.mkDefault false;
}
