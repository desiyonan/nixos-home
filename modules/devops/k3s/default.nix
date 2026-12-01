{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.modules.devops.k3s;
  isServer = cfg.role == "server";
  bootstrap = isServer && cfg.server.bootstrap;
  tail = config.services.tailscale;
  runtimeConfig = "/run/k3s-overlay/config.json";
  tcpPorts = [
    6443
    2379
    2380
    10250
  ];
  udpPorts = [ 8472 ];
  portSet = ports: "{ ${lib.concatMapStringsSep ", " toString ports} }";
  runtimeSettings = {
    "data-dir" = cfg.dataDir;
    "flannel-iface" = tail.interfaceName;
  }
  // lib.optionalAttrs isServer (
    {
      "tls-san" = [ cfg.apiHost ];
      "cluster-cidr" = cfg.server.podCIDR;
      "service-cidr" = cfg.server.serviceCIDR;
      "flannel-backend" = "vxlan";
      "egress-selector-mode" = "cluster";
      "secrets-encryption" = true;
    }
    // lib.optionalAttrs (!cfg.server.etcd) {
      "disable-etcd" = true;
    }
  );
  ingressRules = pkgs.writeText "k3s-overlay-ingress.nft" ''
    add table inet k3s_overlay
    flush table inet k3s_overlay
    table inet k3s_overlay {
      chain input {
        type filter hook input priority -5; policy accept;
        iifname "lo" return
        iifname "${tail.interfaceName}" ip saddr ${cfg.headscale.ipv4Prefix} return
        iifname "cni0" ip saddr ${cfg.server.podCIDR} tcp dport { 6443, 10250 } return
        tcp dport ${portSet tcpPorts} drop
        udp dport ${portSet udpPorts} drop
      }
    }
  '';
in
{
  imports = [ ./cluster/cosmos.nix ];

  options.modules.devops.k3s = {
    enable = lib.mkEnableOption "K3s over Headscale";

    cluster = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum [ "cosmos" ]);
      default = null;
      description = "Select a predefined K3s cluster to enable on this host.";
    };

    role = lib.mkOption {
      type = lib.types.enum [
        "server"
        "agent"
      ];
      description = "K3s node role.";
    };

    apiHost = lib.mkOption {
      type = lib.types.nonEmptyStr;
      description = "Private DNS name used to register nodes and access the Kubernetes API.";
    };

    apiAddress = lib.mkOption {
      type = lib.types.nullOr lib.types.nonEmptyStr;
      default = null;
      description = "Optional private address to map to apiHost in the local hosts file.";
    };

    nodeName = lib.mkOption {
      type = lib.types.nonEmptyStr;
      default = config.networking.hostName;
      description = "Kubernetes node name.";
    };

    nodeIP = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "[0-9.]+");
      default = null;
      description = "Expected Headscale IPv4 address; otherwise use the currently assigned address.";
    };

    dataDir = lib.mkOption {
      type = lib.types.path;
      description = "Persistent state directory for this cluster.";
    };

    tokenFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Runtime join token file; omit on the first server to generate its server token.";
    };

    headscale = {
      loginServer = lib.mkOption {
        type = lib.types.nonEmptyStr;
        description = "Headscale control URL that must be active before K3s starts.";
      };

      ipv4Prefix = lib.mkOption {
        type = lib.types.strMatching "[0-9.]+/[0-9]+";
        description = "Headscale IPv4 source prefix for K3s traffic.";
      };

      acceptRoutes = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Require the local Tailscale client to accept Headscale subnet routes.";
      };
    };

    server = {
      bootstrap = lib.mkEnableOption "initialization of a new embedded etcd cluster";

      etcd = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Participate in embedded etcd; disable for an intermittently connected server.";
      };

      agentTokenFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Runtime file for the separate agent token configured on every server.";
      };

      podCIDR = lib.mkOption {
        type = lib.types.strMatching "[0-9.]+/[0-9]+";
        default = "10.42.0.0/16";
        description = "Cluster-wide pod CIDR.";
      };

      serviceCIDR = lib.mkOption {
        type = lib.types.str;
        default = "10.43.0.0/16";
        description = "Cluster-wide Service CIDR.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !cfg.server.bootstrap || (isServer && cfg.server.etcd);
        message = "K3s bootstrap requires a server with embedded etcd.";
      }
      {
        assertion = bootstrap || cfg.tokenFile != null;
        message = "Joining K3s nodes require a runtime token file.";
      }
      {
        assertion = !isServer || cfg.server.agentTokenFile != null;
        message = "K3s servers require a distinct runtime agent token file.";
      }
    ];

    services.tailscale.enable = true;

    networking.hosts = lib.mkIf (cfg.apiAddress != null) {
      ${cfg.apiAddress} = [ cfg.apiHost ];
    };

    # Allow only the required K3s ports through the NixOS firewall on peers.
    # s01 uses routerd instead, so the independent guard below applies there too.
    networking.firewall.interfaces = {
      ${tail.interfaceName} = {
        allowedTCPPorts = [
          10250
        ]
        ++ lib.optional isServer 6443
        ++ lib.optionals (isServer && cfg.server.etcd) [
          2379
          2380
        ];
        allowedUDPPorts = udpPorts;
      };
      cni0.allowedTCPPorts = [ 10250 ] ++ lib.optional isServer 6443;
    };

    services.k3s = {
      enable = true;
      inherit (cfg) role nodeName tokenFile;
      clusterInit = bootstrap;
      serverAddr = lib.optionalString (!bootstrap) "https://${cfg.apiHost}:6443";
      agentTokenFile = lib.mkIf isServer cfg.server.agentTokenFile;
      configPath = runtimeConfig;
      disable = lib.optionals isServer [
        "traefik"
        "servicelb"
      ];
    };

    systemd.services.k3s-overlay-ingress = {
      description = "Restrict K3s ports to the Headscale interface";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${lib.getExe pkgs.nftables} -f ${ingressRules}";
        ExecStop = "-${lib.getExe pkgs.nftables} delete table inet k3s_overlay";
      };
    };

    systemd.services.k3s = {
      requires = [ "k3s-overlay-ingress.service" ];
      partOf = [ "k3s-overlay-ingress.service" ];
      wants = [ "tailscaled.service" ];
      after = [
        "k3s-overlay-ingress.service"
        "tailscaled.service"
      ];
      serviceConfig = {
        RuntimeDirectory = "k3s-overlay";
        RuntimeDirectoryMode = "0700";
        RestartSec = lib.mkForce "15s";
      };
      preStart = ''
        tailscale=${lib.getExe tail.package}
        jq=${lib.getExe pkgs.jq}
        if ! "$tailscale" debug prefs | "$jq" -e \
          --arg url ${lib.escapeShellArg cfg.headscale.loginServer} \
          --argjson acceptRoutes ${builtins.toJSON cfg.headscale.acceptRoutes} '
          (.ControlURL | rtrimstr("/")) == $url and
          .RouteAll == $acceptRoutes and .CorpDNS == false and .NetfilterMode == 0
        ' >/dev/null; then
          echo "K3s requires the configured Headscale login and route acceptance, with Tailscale DNS and netfilter disabled." >&2
          exit 1
        fi

        node_ip=$("$tailscale" ip -4)
        if ! ${lib.getExe' pkgs.iproute2 "ip"} -j -4 address show dev ${lib.escapeShellArg tail.interfaceName} |
          "$jq" -e --arg ip "$node_ip" 'any(.[].addr_info[]; .local == $ip)' >/dev/null; then
          echo "K3s requires the local Headscale IPv4 address on its tunnel interface." >&2
          exit 1
        fi
        ${lib.optionalString (cfg.nodeIP != null) ''
          if [ "$node_ip" != ${lib.escapeShellArg cfg.nodeIP} ]; then
            echo "The assigned Headscale IPv4 address differs from the configured K3s node address." >&2
            exit 1
          fi
        ''}
        ${lib.concatMapStrings
          (file: ''
            if [ ! -s ${lib.escapeShellArg file} ]; then
              echo "K3s is waiting for its runtime token file." >&2
              exit 1
            fi
          '')
          (
            lib.filter (file: file != null) [
              cfg.tokenFile
              (if isServer then cfg.server.agentTokenFile else null)
            ]
          )
        }

        umask 077
        "$jq" --arg ip "$node_ip" '. + {"node-ip": $ip}${lib.optionalString isServer " + {\"advertise-address\": $ip}"}' \
          ${pkgs.writeText "k3s-overlay-settings.json" (builtins.toJSON runtimeSettings)} > ${runtimeConfig}
      '';
    };
  };
}
