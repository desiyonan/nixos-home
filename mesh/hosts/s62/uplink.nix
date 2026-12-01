{ lib, ... }:
{
  networking.useDHCP = lib.mkForce false;
  systemd.network.networks."50-ens17" = {
    matchConfig.Name = "ens17";
    networkConfig = {
      Address = [
        "45.144.136.16/24"
        "2001:df1:7880:100::871/64"
      ];
      DNS = [
        "172.16.36.100"
        "172.16.36.101"
      ];
    };
    routes = [
      {
        Destination = "0.0.0.0/0";
        Gateway = "45.144.136.254";
      }
      {
        Destination = "::/0";
        Gateway = "2001:df1:7880:100::1";
      }
    ];
  };
}
