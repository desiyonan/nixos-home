{ config, lib, ... }:

let
  hostName = config.networking.hostName;
  nodeNumber = builtins.match "srimsiuh-([0-9]{2})" hostName;
  shortName = if nodeNumber == null then hostName else "s${builtins.head nodeNumber}";
in
{
  services.openiscsi = {
    enable = true;
    name = lib.mkDefault "iqn.2026-11.tech.dnfn:cosmos.${shortName}";
  };

  environment.etc."iscsi/cosmos-iscsiadm".source =
    "${config.services.openiscsi.package}/bin/iscsiadm";

  services.k3s.nodeLabel = [ "cosmos.dnfn.tech/s03-iscsi=true" ];
}
