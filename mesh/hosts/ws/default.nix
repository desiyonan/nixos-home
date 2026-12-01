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
  ++ [
    mesh.networks.easytier
    mesh.profiles.cosmos-iscsi
  ];

  networking.hostName = "ws";
  system.stateVersion = "26.05";
}
