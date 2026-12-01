{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.modules.devops;
in
{
  config = lib.mkIf (cfg.enable && cfg.k9s.enable) {
    environment.systemPackages = [ pkgs.k9s ];
  };
}
