{ config, ... }:

{
  services.openiscsi = {
    enable = true;
    name = "iqn.2026-11.tech.dnfn:cosmos.s71";
  };

  environment.etc."iscsi/cosmos-iscsiadm".source =
    "${config.services.openiscsi.package}/bin/iscsiadm";
}
