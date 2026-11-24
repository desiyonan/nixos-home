{ config, lib, pkgs, ... }:

let
  disabledFile = "${config.services.nixos-router.backend.managed.apiStateDir}/cloudflare-ddns.disabled";
  checkEnabled = pkgs.writeShellScript "s01-cloudflare-ddns-enabled" ''
    marker=${lib.escapeShellArg disabledFile}
    [[ ! -e "$marker" && ! -L "$marker" ]]
  '';
  updater = pkgs.runCommand "s01-cloudflare-ddns" { nativeBuildInputs = [ pkgs.python3 ]; } ''
    cp ${./update.py} update.py
    cp ${./test_update.py} test_update.py
    python3 -B test_update.py
    install -Dm644 update.py "$out/update.py"
  '';
in
{
  systemd.services.nixos-router-backend.environment.NIXOS_ROUTER_MANAGED_DDNS_RECORD = "s01.dnfn.tech";

  systemd.services.s01-cloudflare-ddns = {
    description = "Update the s01 Cloudflare DNS-only A record";
    path = [ pkgs.iproute2 ];
    environment.SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    unitConfig.ConditionPathExists = "/var/lib/cloudflare-ddns/credentials.json";
    serviceConfig = {
      Type = "oneshot";
      # This check needs read access to the router API's private state directory.
      ExecCondition = "+${checkEnabled}";
      ExecStart = "${pkgs.python3}/bin/python3 -I ${updater}/update.py";
      TimeoutStartSec = "35s";
      # Provision this host-local file as root:root 0600, containing
      # {"zone_id": "...", "api_token": "..."} for DNS Write on dnfn.tech.
      LoadCredential = [ "cloudflare:/var/lib/cloudflare-ddns/credentials.json" ];
      DynamicUser = true;
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      RestrictAddressFamilies = [ "AF_UNIX" "AF_NETLINK" "AF_INET" "AF_INET6" ];
    };
  };

  systemd.timers.s01-cloudflare-ddns = {
    description = "Periodically check the s01 PPPoE IPv4 address";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "1min";
      OnUnitActiveSec = "5min";
      AccuracySec = "15s";
    };
  };
}
