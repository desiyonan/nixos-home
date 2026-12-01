{ lib, ... }:
{
  networking.useDHCP = lib.mkDefault true;
  systemd.network.networks."50-eth0" = {
    matchConfig.Name = "eth0";
    networkConfig.DHCP = "yes";
  };
}
