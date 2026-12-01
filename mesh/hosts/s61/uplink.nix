{ lib, ... }:
{
  networking.useDHCP = lib.mkDefault true;
  systemd.network.networks."50-ens5" = {
    matchConfig.Name = "ens5";
    networkConfig.DHCP = "yes";
  };
}
