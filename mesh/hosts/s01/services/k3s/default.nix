{
  config,
  lib,
  pkgs,
  ...
}:

let
  dropInDir = "${config.modules.devops.k3s.dataDir}/agent/etc/kubelet.conf.d";
  dropIn = "${dropInDir}/20-s01-reserved.conf";
  source = ./kubelet-reserved.conf;
  coreutils = lib.getExe' pkgs.coreutils;
in
{
  systemd.services = {
    k3s = {
      requires = [ "s01-kubelet-reservations.service" ];
      after = [ "s01-kubelet-reservations.service" ];
      restartTriggers = [ source ];
    };

    s01-kubelet-reservations = {
      description = "Install the s01 kubelet resource reservations";
      partOf = [ "k3s.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = [
          "${coreutils "mkdir"} -p -m 0700 -- ${dropInDir}"
          "${coreutils "install"} -m 0600 -- ${source} ${dropIn}"
        ];
        ExecStopPost = "${coreutils "rm"} -f -- ${dropIn}";
      };
    };
  };
}
