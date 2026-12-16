# Public binary cache for this project's kernel and Denial closures.
#
# Flake rebuilds read the same settings from nixConfig; this keeps ordinary Nix
# commands on the running system using the cache as well.
{
  nix.settings = {
    extra-substituters = [ "https://nixos-sheng.cachix.org" ];
    extra-trusted-public-keys = [
      "nixos-sheng.cachix.org-1:sZk2C+LKVnPSRyGGprFft8ZFXUF07Hr/XiQFOyOp+yY="
    ];
  };
}
