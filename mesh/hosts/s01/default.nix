{ lib, mesh, ... }:
{
  imports = lib.listModules ./. ++ [
    mesh.networks.easytier
  ];

  networking.hostName = "srimsiuh-01";
  system.stateVersion = "26.05";
}
