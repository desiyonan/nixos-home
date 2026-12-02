# 阿里云轻量，西南1（成都）。实例 835ff9234f43424689bd6d7415e96f90，
# 公网 47.109.88.141；客户机地址由 DHCP 下发。
{ lib, ... }:
{
  networking.useDHCP = lib.mkDefault true;
  systemd.network.networks."50-uplink" = {
    matchConfig.Name = "ens5 eth0";
    networkConfig.DHCP = "yes";
  };
}
