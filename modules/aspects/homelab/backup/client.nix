{ self, ... }:
{
  flake.modules.nixos.homelab-backup-client =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      server = self.nixosConfigurations.zaza.config.homelab.domain;
      cfg = config.homelab.backup;
      job = config.networking.hostName;
      sqliteRoot = "/var/backup/sqlite";
      snapshot =
        name: db:
        let
          dir = "${sqliteRoot}/${name}";
        in
        ''
          rm -f ${dir}/${name}.db.tmp
          SQLITE_TMPDIR=${dir} ${pkgs.util-linux}/bin/runuser -u ${db.user} -- \
            ${lib.getExe pkgs.sqlite} -readonly ${db.path} ".timeout 30000" "VACUUM INTO '${dir}/${name}.db.tmp'"
          mv ${dir}/${name}.db.tmp ${dir}/${name}.db
        '';
      ping = config.sops.secrets.backup_ping_url.path;
    in
    {
      key = "homelab-backup-client";

      imports = [ self.modules.nixos.sops ];

      options.homelab.backup = {
        paths = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          description = "Paths this host backs up nightly into its own repository on zaza's rest-server.";
        };
        exclude = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "restic exclude patterns; anchor them to absolute paths.";
        };
        prepare = lib.mkOption {
          type = lib.types.lines;
          default = "";
          description = "Shell run as root before every backup; a failure fails the backup.";
        };
        sqlite = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule {
              options = {
                path = lib.mkOption { type = lib.types.path; };
                user = lib.mkOption { type = lib.types.str; };
              };
            }
          );
          default = { };
          description = "SQLite databases backed up as a VACUUM INTO copy, taken as their owner, instead of the live file.";
        };
        healthcheck = lib.mkEnableOption "pinging the sops-held backup_ping_url after a successful backup, and its /fail endpoint after a failed one";
      };

      config = {
        homelab.backup = lib.mkIf (cfg.sqlite != { }) {
          paths = [ sqliteRoot ];
          exclude = lib.mapAttrsToList (_: db: "${db.path}*") cfg.sqlite;
        };

        sops.secrets = {
          restic_password = { };
          restic_rest_env = { };
          backup_ping_url = lib.mkIf cfg.healthcheck { };
        };

        systemd.tmpfiles.rules = lib.mkIf (cfg.sqlite != { }) (
          [ "d ${sqliteRoot} 0755 root root -" ]
          ++ lib.mapAttrsToList (
            name: db: "d ${sqliteRoot}/${name} 0700 ${db.user} ${config.users.users.${db.user}.group} -"
          ) cfg.sqlite
        );

        services.restic.backups.${job} = {
          repository = "rest:https://backup.${server}/${job}/";
          passwordFile = config.sops.secrets.restic_password.path;
          environmentFile = config.sops.secrets.restic_rest_env.path;
          initialize = true;
          inherit (cfg) paths exclude;
          extraBackupArgs = [ "--retry-lock=30m" ];
          backupPrepareCommand = lib.mkIf (cfg.prepare != "" || cfg.sqlite != { }) ''
            #!${pkgs.runtimeShell}
            set -euo pipefail
            ${cfg.prepare}
            ${lib.concatStrings (lib.mapAttrsToList snapshot cfg.sqlite)}
          '';
          backupCleanupCommand = lib.mkIf cfg.healthcheck ''
            #!${pkgs.runtimeShell}
            if [ "$SERVICE_RESULT" = success ]; then
              ${lib.getExe pkgs.curl} -fsS -m 10 --retry 3 -o /dev/null "$(cat ${ping})"
            else
              ${lib.getExe pkgs.curl} -fsS -m 10 --retry 3 -o /dev/null "$(cat ${ping})/fail"
            fi
          '';
          timerConfig = {
            OnCalendar = "03:30";
            Persistent = true;
            RandomizedDelaySec = "30m";
          };
        };

        systemd.services."restic-backups-${job}" = lib.mkMerge [
          {
            unitConfig.RequiresMountsFor = cfg.paths;
            serviceConfig = {
              CPUSchedulingPolicy = "idle";
              IOWeight = 10;
            };
          }
          (lib.mkIf config.services.restic.server.enable {
            wants = [
              "nginx.service"
              "restic-rest-server.service"
            ];
            after = [
              "nginx.service"
              "restic-rest-server.service"
            ];
          })
        ];
      };
    };
}
