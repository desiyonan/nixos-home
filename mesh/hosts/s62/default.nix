{ lib, mesh, ... }:
{
  imports = lib.listModules ./. ++ [
    mesh.networks.easytier
    mesh.profiles.cosmos-iscsi
    mesh.profiles.vps-base
    mesh.profiles.bbr
  ];

  networking.hostName = "srimsiuh-62";
  system.stateVersion = "26.05";
}
