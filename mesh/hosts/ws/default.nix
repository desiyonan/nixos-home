{
  gaze,
  lib,
  mesh,
  ...
}:
{
  imports = [
    gaze.nixosModules.default
  ]
  ++ lib.listModules ./.
  ++ [ mesh.networks.easytier ];

  networking.hostName = "ws";
  system.stateVersion = "26.05";
}
