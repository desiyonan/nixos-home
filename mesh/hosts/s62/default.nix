{ lib, mesh, ... }:
{
  imports = lib.listModules ./. ++ [
    mesh.networks.easytier
    mesh.profiles.vps-base
    mesh.profiles.bbr
  ];

  networking.hostName = "srimsiuh-62";
  system.stateVersion = "26.05";
}
