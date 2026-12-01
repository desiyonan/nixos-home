{
  config,
  disko,
  lib,
  modulesPath,
  ...
}:
{
  imports = [
    disko.nixosModules.disko
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disko.nix
  ];

  hardware.enableAllFirmware = false;
  hardware.enableRedistributableFirmware = false;
  boot.supportedFilesystems.zfs = false;
  boot.supportedFilesystems.bcachefs = false;
  boot.loader.grub = {
    enable = true;
    device = lib.mkDefault config.disko.devices.disk.disk1.device;
  };
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
