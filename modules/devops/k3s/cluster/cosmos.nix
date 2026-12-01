{
  config,
  lib,
  pkgs,
  secret-hub,
  ...
}:

let
  cfg = config.modules.devops.k3s;
  secretPrefix = "clusters/cosmos/k3s";
  agentToken = "${secretPrefix}/agent-token";
  bootstrapCA = "${secretPrefix}/bootstrap-ca";
  joinToken = if cfg.role == "agent" then agentToken else "${secretPrefix}/server-token";
  requiredSecrets = [
    joinToken
  ]
  ++ lib.optional (cfg.role == "server") agentToken
  ++ lib.optional cfg.server.bootstrap bootstrapCA;
  rootCA = "${secret-hub.outPath}/public/${secretPrefix}/root-ca.crt";
  bootstrapAddress = "100.96.0.2";
  installCA = cfg.enable && cfg.server.bootstrap;
  serverDir = "${cfg.dataDir}/server";
  manifestsDir = "${serverDir}/manifests";
  tlsDir = "${serverDir}/tls";
  tlsStaging = "${serverDir}/.tls-install";
  test = lib.getExe' pkgs.coreutils "test";
  stagingRules = pkgs.writeText "cosmos-ca-tmpfiles.conf" ''
    d ${serverDir} 0700 - - -
    D ${tlsStaging} 0700 - - -
  '';
in
{
  config = lib.mkIf (cfg.cluster == "cosmos") {
    modules.devops.k3s = {
      enable = true;
      apiHost = "cos.dnfn.tech";
      # Enroll s01 first and verify its assigned IP before starting K3s.
      apiAddress = lib.mkDefault bootstrapAddress;
      nodeIP = lib.mkIf cfg.server.bootstrap (lib.mkDefault bootstrapAddress);
      dataDir = "/var/lib/cosmos/k3s";
      tokenFile = lib.mkDefault "/run/secrets/${joinToken}";

      headscale = {
        loginServer = "https://hs.dnfn.tech:24443";
        ipv4Prefix = "100.96.0.0/16";
      };

      server.agentTokenFile = lib.mkDefault "/run/secrets/${agentToken}";
    };

    secret-hub.extraSecrets = requiredSecrets;
    assertions = [
      {
        assertion = builtins.pathExists rootCA;
        message = "The secret-hub input must include public/${secretPrefix}/root-ca.crt.";
      }
    ];
    warnings =
      map (name: "Cosmos: secret-hub input lacks data/${name}; K3s needs its decrypted runtime file.")
        (lib.filter (name: !(builtins.pathExists (secret-hub.outPath + "/data/${name}"))) requiredSecrets);

    systemd.services.k3s = lib.mkMerge [
      (lib.mkIf (cfg.enable && cfg.role == "server") {
        # Keep the K3s NodeHosts controller and the resources from an existing AddOn.
        preStart = lib.mkAfter ''
          ${lib.getExe' pkgs.coreutils "mkdir"} -p -m 0700 -- ${lib.escapeShellArg manifestsDir}
          ${lib.getExe' pkgs.coreutils "touch"} -- ${lib.escapeShellArg "${manifestsDir}/coredns.yaml.skip"}
        '';
      })
      (lib.mkIf installCA {
        requires = [ "cosmos-ca-install.service" ];
        after = [ "cosmos-ca-install.service" ];
        serviceConfig.ExecStartPre = [
          "${test} -d ${tlsDir} -a ! -L ${tlsDir} -a -s ${tlsDir}/server-ca.crt"
        ];
      })
    ];

    systemd.services.cosmos-ca-install = lib.mkIf installCA {
      description = "Install the Cosmos CA on first start";
      unitConfig = {
        ConditionPathExists = [
          "!${tlsDir}"
          "!${serverDir}/db"
        ];
        ConditionPathIsSymbolicLink = [
          "!${tlsDir}"
          "!${serverDir}/db"
        ];
      };
      serviceConfig = {
        Type = "oneshot";
        UMask = "0077";
        ExecStart = [
          "${lib.getExe' pkgs.systemd "systemd-tmpfiles"} --remove --create ${stagingRules}"
          "${lib.getExe pkgs.gnutar} --no-same-owner --no-same-permissions -xf /run/secrets/${bootstrapCA} -C ${tlsStaging}"
          "${test} -s ${tlsStaging}/server-ca.crt"
          "${lib.getExe' pkgs.coreutils "mv"} -T -- ${tlsStaging} ${tlsDir}"
        ];
      };
    };
  };
}
