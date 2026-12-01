{ gaze, ... }:

{ pkgs, ... }:

{
  imports = [
    gaze.nixosModules.default
    ./configuration.nix
    ./modules.nix
    ../common/easytier.nix
  ];
}
