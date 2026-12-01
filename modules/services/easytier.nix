{
  config,
  lib,
  pkgs,
  secret-hub,
  ...
}:

let
  cfg = config.modules.easytier;
  secretPath = "/run/secrets/${cfg.secretRel}";
  tcpProtocols = [
    "tcp"
    "ws"
    "wss"
    "faketcp"
  ];
  udpProtocols = [
    "udp"
    "wg"
    "quic"
  ];
  needsTCP = cfg.listen && lib.any (p: builtins.elem p tcpProtocols) cfg.listenProtocols;
  needsUDP = cfg.listen && lib.any (p: builtins.elem p udpProtocols) cfg.listenProtocols;
  listeners =
    if cfg.listen then
      map (proto: "${proto}://0.0.0.0:${toString cfg.port}") cfg.listenProtocols
    else
      [ ];
  proxyNetworks = map (cidr: { inherit cidr; }) cfg.proxyNetworks;
in
{
  options.modules.easytier = {
    enable = lib.mkEnableOption "EasyTier decentralized mesh VPN";

    instanceName = lib.mkOption {
      type = lib.types.nonEmptyStr;
      default = "mesh";
      description = "EasyTier instance name (systemd unit easytier-<instanceName>).";
    };

    networkName = lib.mkOption {
      type = lib.types.nonEmptyStr;
      default = "dnfn-mesh";
      description = "EasyTier network identity name shared by all peers.";
    };

    secretRel = lib.mkOption {
      type = lib.types.nonEmptyStr;
      default = "networks/easytier/env";
      description = ''
        Relative path under secret-hub data/ providing the EnvironmentFile
        (containing ET_NETWORK_SECRET=...) mounted at /run/secrets/<secretRel>.
      '';
    };

    hostname = lib.mkOption {
      type = lib.types.nonEmptyStr;
      default = config.networking.hostName;
      description = "Hostname advertised inside the EasyTier mesh.";
    };

    ipv4 = lib.mkOption {
      type = lib.types.nullOr lib.types.nonEmptyStr;
      default = null;
      description = "Static virtual IPv4 CIDR for this node (e.g. 10.144.144.1/24).";
    };

    dhcp = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Automatically assign virtual IPv4 via EasyTier DHCP.";
    };

    devName = lib.mkOption {
      type = lib.types.nonEmptyStr;
      default = "et0";
      description = "Virtual TUN interface name created by EasyTier.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 11010;
      description = "Listening port when listen is enabled.";
    };

    listen = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Accept incoming peer connections on port.";
    };

    listenProtocols = lib.mkOption {
      type = lib.types.listOf (
        lib.types.enum [
          "tcp"
          "udp"
          "ws"
          "wss"
          "wg"
          "quic"
          "faketcp"
        ]
      );
      default = [
        "tcp"
        "udp"
      ];
      description = "Transport protocols to listen on when listen is enabled.";
    };

    peers = lib.mkOption {
      type = lib.types.listOf lib.types.nonEmptyStr;
      default = [ ];
      description = "Initial peer URIs (e.g. tcp://s01.dnfn.tech:11010).";
    };

    defaultProtocol = lib.mkOption {
      type = lib.types.enum [
        "tcp"
        "udp"
        "ws"
        "wss"
        "wg"
        "quic"
        "faketcp"
      ];
      default = "tcp";
      description = "Default transport protocol when initiating peer connections.";
    };

    disableUdpHolePunching = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Disable UDP hole punching (recommended behind UDP-throttled NAT).";
    };

    enableIPv6 = lib.mkOption {
      type = lib.types.bool;
      default = config.modules.network.enableIPv6;
      description = "Allow EasyTier to use IPv6 transport.";
    };

    latencyFirst = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Prefer lowest-latency direct or multi-hop route.";
    };

    multiThread = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Use multi-threaded EasyTier runtime.";
    };

    privateMode = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Reject foreign networks / peers without matching network secret.";
    };

    proxyNetworks = lib.mkOption {
      type = lib.types.listOf lib.types.nonEmptyStr;
      default = [ ];
      description = "Local CIDRs to export to other EasyTier peers.";
    };

    rpcPortal = lib.mkOption {
      type = lib.types.nonEmptyStr;
      default = "127.0.0.1:15888";
      description = "Local RPC portal address for easytier-cli inspection.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Open listening port in networking.firewall when listen is enabled.";
    };

    trustInterface = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Trust the EasyTier TUN interface in networking.firewall.";
    };

    extraFlags = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Additional settings merged into the EasyTier [flags] TOML table.";
    };

    hosts = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      description = "Static /etc/hosts mappings for EasyTier peers.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.dhcp || cfg.ipv4 != null;
        message = "modules.easytier requires either ipv4 or dhcp = true.";
      }
    ];

    warnings =
      lib.optional (!(builtins.pathExists (secret-hub.outPath + "/data/${cfg.secretRel}")))
        "EasyTier: secret-hub input lacks data/${cfg.secretRel}; easytier-${cfg.instanceName} requires its decrypted EnvironmentFile at ${secretPath}.";

    secret-hub.extraSecrets = [ cfg.secretRel ];

    services.easytier = {
      enable = true;
      instances.${cfg.instanceName} = {
        enable = true;
        environmentFiles = [ secretPath ];
        settings = {
          instance_name = cfg.instanceName;
          hostname = cfg.hostname;
          network_name = cfg.networkName;
          ipv4 = cfg.ipv4;
          dhcp = cfg.dhcp;
          inherit listeners;
          peers = cfg.peers;
        };
        extraSettings = {
          rpc_portal = cfg.rpcPortal;
          console_logger.level = "warn";
          file_logger.level = "off";
          flags = {
            dev_name = cfg.devName;
            default_protocol = cfg.defaultProtocol;
            latency_first = cfg.latencyFirst;
            multi_thread = cfg.multiThread;
            private_mode = cfg.privateMode;
            enable_ipv6 = cfg.enableIPv6;
            disable_udp_hole_punching = cfg.disableUdpHolePunching;
            relay_network_whitelist = cfg.networkName;
          }
          // cfg.extraFlags;
        }
        // lib.optionalAttrs (proxyNetworks != [ ]) {
          proxy_network = proxyNetworks;
        };
      };
    };

    networking.hosts = cfg.hosts;

    networking.firewall = lib.mkIf config.networking.firewall.enable {
      allowedTCPPorts = lib.mkIf (cfg.openFirewall && needsTCP) [ cfg.port ];
      allowedUDPPorts = lib.mkIf (cfg.openFirewall && needsUDP) [ cfg.port ];
      trustedInterfaces = lib.mkIf cfg.trustInterface [ cfg.devName ];
    };
  };
}
