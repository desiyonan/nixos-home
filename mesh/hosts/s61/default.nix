{ lib, mesh, ... }:
{
  imports = lib.listModules ./. ++ [
    mesh.networks.easytier
    mesh.profiles.vps-base
  ];

  networking.hostName = "srimsiuh-61";
  system.stateVersion = "26.05";
}
