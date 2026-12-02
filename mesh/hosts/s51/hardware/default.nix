{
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
  boot.loader = {
    efi.canTouchEfiVariables = true;
    systemd-boot = {
      enable = true;
      configurationLimit = 5;
    };
  };
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
