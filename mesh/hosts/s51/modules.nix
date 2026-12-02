{ lib, ... }:
{
  modules.network.enable = true;
  modules.network.enableIPv6 = false;
  modules.network.networkManager.enable = false;
  modules.network.resolved.enable = true;
  modules.network.proxy.enable = false;

  modules.openssh.enable = true;
  networking.enableIPv6 = false;
  nixpkgs.config.allowUnfree = true;
  users.users.dnf.extraGroups = lib.mkForce [
    "users"
    "wheel"
  ];
  services.journald.extraConfig = ''
    SystemMaxUse=50M
    RuntimeMaxUse=30M
    MaxRetentionSec=7day
  '';
  modules.vlan = {
    enable = true;
    zerotier.joinNetworks = lib.mkAfter [ "958563d1c2000001" ];
  };

  modules.graphical.enable = false;
  modules.devops.enable = false;
  modules.devops.k3s = {
    cluster = "cosmos";
    role = "agent";
  };
  modules.develop.enable = false;
}
