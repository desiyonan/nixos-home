{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.modules.x3-ui;
  x3ui = cfg.package;
  persistentDatabase = cfg.databaseStateDirectory != null;
  databaseDirectory =
    if persistentDatabase then "/var/lib/${cfg.databaseStateDirectory}" else cfg.dataDir;
in
{
  options.modules.x3-ui = {
    enable = lib.mkEnableOption "3x-ui Xray panel";

    package = lib.mkPackageOption pkgs "x3-ui" { };

    databaseStateDirectory = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "[a-zA-Z0-9_-]+");
      default = null;
      example = "3x-ui-db";
      description = ''
        Persistent directory under /var/lib for the writable database.
        The database from dataDir seeds this directory on first start.
      '';
    };

    dataDir = lib.mkOption {
      type = lib.types.path;
      default = "/var/lib/3x-ui";
      description = ''
        Directory for x-ui.db and runtime files. Panel settings (port, credentials,
        TLS paths, inbounds) are read only from the database; provision it via
        secret-hub bind mount or other means, and update the encrypted snapshot
        in secrets to change initial state.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.x3-ui = {
      isSystemUser = true;
      group = "x3-ui";
      description = "3x-ui service user";
    };

    users.groups.x3-ui = { };

    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0755 x3-ui x3-ui -"
      "d ${cfg.dataDir}/bin 0755 x3-ui x3-ui -"
      "d ${cfg.dataDir}/logs 0755 x3-ui x3-ui -"
    ];

    systemd.services.x3-ui = {
      description = "3x-ui Xray Panel";
      after = [
        "network.target"
        "sops-nix.service"
      ];
      wantedBy = [ "multi-user.target" ];

      environment = {
        XUI_DB_FOLDER = databaseDirectory;
        XUI_BIN_FOLDER = "${cfg.dataDir}/bin";
        XUI_LOG_FOLDER = "${cfg.dataDir}/logs";
      };

      preStart = ''
        set -euo pipefail
        mkdir -p ${lib.escapeShellArg cfg.dataDir}/{bin,logs}
      ''
      + (
        if x3ui.bundlesXray or false then
          ''
            for asset in ${x3ui}/lib/3x-ui/bin/*; do
              ln -sfn -- "$asset" ${lib.escapeShellArg cfg.dataDir}/bin/
            done
          ''
        else
          ''
            ln -sf ${pkgs.xray}/bin/xray ${lib.escapeShellArg cfg.dataDir}/bin/xray-linux-amd64
          ''
      )
      + lib.optionalString persistentDatabase ''
        seed=${lib.escapeShellArg (cfg.dataDir + "/x-ui.db")}
        database=${lib.escapeShellArg (databaseDirectory + "/x-ui.db")}
        if [[ ! -e "$database" ]]; then
          test -s "$seed"
          temporary="$(mktemp "$database.XXXXXXXX")"
          trap 'unlink "$temporary"' EXIT
          install -m 0600 -o x3-ui -g x3-ui "$seed" "$temporary"
          mv -T -- "$temporary" "$database"
          trap - EXIT
        fi
      '';

      serviceConfig = {
        Type = "simple";
        ExecStart = "${x3ui}/bin/3x-ui";
        WorkingDirectory = cfg.dataDir;
        Restart = "on-failure";
        RestartSec = "10s";
        PermissionsStartOnly = true;
        User = "x3-ui";
        Group = "x3-ui";
        StateDirectory = [
          "3x-ui"
          "3x-ui/bin"
          "3x-ui/logs"
        ]
        ++ lib.optional persistentDatabase cfg.databaseStateDirectory;
        StateDirectoryMode = "0755";
        AmbientCapabilities = [
          "CAP_NET_BIND_SERVICE"
          "CAP_NET_ADMIN"
        ];
        CapabilityBoundingSet = [
          "CAP_NET_BIND_SERVICE"
          "CAP_NET_ADMIN"
        ];
      };
    };

    environment.systemPackages = [ x3ui ];
  };
}
