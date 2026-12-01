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
  config = lib.mkIf (cfg.enable && cfg.gcloud.enable) {
    environment.systemPackages = [
      (pkgs.google-cloud-sdk.withExtraComponents [
        pkgs.google-cloud-sdk.components.gke-gcloud-auth-plugin
      ])
    ];
  };
}
