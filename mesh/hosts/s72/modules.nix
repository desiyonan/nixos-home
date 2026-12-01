{ lib, ... }:

{
  modules.network.enable = true;
  modules.network.enableIPv6 = true;
  modules.network.networkManager.enable = false;
  modules.network.resolved.enable = true;
  modules.network.proxy.enable = false;

  modules.openssh.enable = true;
  networking.enableIPv6 = true;
  users.users.dnf.extraGroups = lib.mkForce [
    "users"
    "wheel"
  ];
  modules.vlan.enable = false;

  modules.graphical.enable = false;
  modules.devops.enable = false;
  modules.devops.k3s = {
    cluster = "cosmos";
    role = "agent";
  };
  modules.develop.enable = false;
}
