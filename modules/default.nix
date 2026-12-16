{
  imports = [
    ./audio.nix
    ./boot-slot.nix
    ./camera.nix
    ./extlinux.nix
    ./firmware.nix
    ./hardware.nix
    ./image.nix
    ./internal-storage.nix
    ./nix-bootstrap.nix
    ./nixos-sheng-cache.nix
    ./serial-console.nix
    ./tmpfs-root.nix
    ./virtual-keyboard.nix
  ];

  services.shengFirmware.enable = true;
}
