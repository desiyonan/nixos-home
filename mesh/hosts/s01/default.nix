{ lib, mesh, ... }:
{
  imports = lib.listModules ./. ++ [
    mesh.networks.easytier
    mesh.profiles.cosmos-iscsi
  ];

  networking.hostName = "srimsiuh-01";
  system.stateVersion = "26.05";
}
