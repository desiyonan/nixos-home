{
  config,
  lib,
  pkgs,
  ...
}:

let
  https = config.s01.headscaleHttps;
  derpEnabled = https.publicPort != null;
  stunPort = 3478;
in

{
  # Headscale's raw HTTP listener is used only by local nginx and Headplane.
  services.headscale = {
    enable = true;
    address = "127.0.0.1";
    port = 28080;
    settings = {
      server_url =
        if https.publicPort == null then
          "http://${config.services.headscale.address}:${toString config.services.headscale.port}"
        else
          "https://${https.domain}:${toString https.publicPort}";
      prefixes = {
        v4 = "100.96.0.0/16";
        v6 = "fd7a:115c:a1e0:100::/64";
      };
      policy.path = toString (
        pkgs.writeText "cosmos-headscale-policy.hujson" (
          builtins.toJSON {
            hosts = {
              "cosmos-v4" = config.services.headscale.settings.prefixes.v4;
              "cosmos-v6" = config.services.headscale.settings.prefixes.v6;
              "ws" = "100.96.0.7/32"; # System Tailscale identity
              "personal-subnet" = "10.18.71.0/24";
            };
            acls = [
              {
                action = "accept";
                src = [ "*" ];
                dst = [
                  "cosmos-v4:*"
                  "cosmos-v6:*"
                ];
              }
              {
                action = "accept";
                proto = "tcp";
                src = [ "ws" ];
                dst = [ "personal-subnet:22,80,443" ];
              }
              {
                action = "accept";
                proto = "icmp";
                src = [ "ws" ];
                dst = [ "personal-subnet:*" ];
              }
            ];
          }
        )
      );
      dns = {
        magic_dns = false;
        override_local_dns = false;
      };
      derp.server = {
        enabled = derpEnabled;
        region_id = 999;
        region_code = "s01";
        region_name = "s01 Headscale";
        verify_clients = true;
        stun_listen_addr = "0.0.0.0:${toString stunPort}";
        private_key_path = "/var/lib/headscale/derp_server_private.key";
        automatically_add_embedded_derp_region = true;
      };
    };
  };

  services.nixos-router.backend.managed.wanUDPPorts = lib.optional derpEnabled stunPort;

  systemd.services.headscale = {
    after = [ "zerotierone.service" ];
    wants = [ "zerotierone.service" ];
    # The management address may appear after zerotier-one has started.
    unitConfig.StartLimitIntervalSec = 0;
  };
}
