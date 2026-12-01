{ lib, ... }:
{
  networking.useDHCP = lib.mkDefault true;
  systemd.network.networks."50-ens3" = {
    matchConfig.Name = "ens3";
    networkConfig.DHCP = "yes";
  };
}
