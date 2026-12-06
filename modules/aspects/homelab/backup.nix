{ self, ... }:
let
  mountPoint = "/mnt/backup";
  dataDir = "${mountPoint}/repos";
  listenAddress = "127.0.0.1:8000";
  textfileDir = "/var/lib/node-exporter-textfile";
  staleHours = 26;
  fullPercent = 90;
  backupClients =
    lib:
    lib.attrNames (
      lib.filterAttrs (
        _: host: lib.hasAttrByPath [ "homelab" "backup" "paths" ] host.config
      ) self.nixosConfigurations
    );
  rule =
    {
      uid,
      title,
      expr,
      threshold,
      summary,
    }:
    {
      inherit uid title;
      condition = "C";
      data = [
        {
          refId = "A";
          datasourceUid = "prometheus";
          relativeTimeRange = {
            from = 600;
            to = 0;
          };
          model = {
            inherit expr;
            instant = true;
            refId = "A";
          };
        }
        {
          refId = "B";
          datasourceUid = "__expr__";
          model = {
            type = "reduce";
            expression = "A";
            reducer = "last";
            refId = "B";
          };
        }
        {
          refId = "C";
          datasourceUid = "__expr__";
          model = {
            type = "threshold";
            expression = "B";
            conditions = [
              {
                evaluator = {
                  type = "gt";
                  params = [ threshold ];
                };
              }
            ];
            refId = "C";
          };
        }
      ];
      noDataState = "Alerting";
      execErrState = "Alerting";
      for = "0s";
      annotations.summary = summary;
    };
in
{
  flake.modules.nixos.homelab-backup-server =
    {
      config,
      pkgs,
      lib,
      utils,
      ...
    }:
    let
      mountUnit = "${utils.escapeSystemdPath mountPoint}.mount";
    in
    {
      imports = [ self.modules.nixos.sops ];

      sops.secrets.restic_htpasswd = {
        owner = "restic";
        restartUnits = [ "restic-rest-server.service" ];
      };

      users.users.restic = {
        home = lib.mkForce "/var/empty";
        createHome = lib.mkForce false;
      };

      services = {
        restic.server = {
          enable = true;
          inherit dataDir listenAddress;
          appendOnly = true;
          htpasswd-file = config.sops.secrets.restic_htpasswd.path;
          extraFlags = [ "--private-repos" ];
        };

        prometheus.exporters.node.extraFlags = [ "--collector.textfile.directory=${textfileDir}" ];

        grafana.provision.alerting.rules.settings = {
          apiVersion = 1;
          groups = [
            {
              orgId = 1;
              name = "backups";
              folder = "Homelab";
              interval = "1m";
              rules = [
                (rule {
                  uid = "backup-stale";
                  title = "Backup stale";
                  expr = "(time() - homelab_backup_newest_snapshot_seconds) / 3600";
                  threshold = staleHours;
                  summary = "Newest snapshot of {{ $labels.repository }} is over ${toString staleHours} hours old, or unknown.";
                })
                (rule {
                  uid = "backup-partition-full";
                  title = "Backup partition full";
                  expr = "100 * (1 - node_filesystem_avail_bytes{mountpoint=\"${mountPoint}\"} / node_filesystem_size_bytes{mountpoint=\"${mountPoint}\"})";
                  threshold = fullPercent;
                  summary = "zaza's ${mountPoint} is over ${toString fullPercent}% full, or not mounted.";
                })
              ];
            }
          ];
        };

        nginx.virtualHosts."backup.${config.homelab.domain}".locations."/" = {
          proxyPass = "http://${listenAddress}";
          extraConfig = ''
            ${config.homelab.privateClientsOnly}
            client_max_body_size 0;
            proxy_request_buffering off;
          '';
        };
      };

      systemd = {
        services = {
          restic-repos-dir = {
            description = "Create the restic repository directory on the backup partition";
            requires = [ mountUnit ];
            after = [ mountUnit ];
            unitConfig.ConditionPathIsMountPoint = mountPoint;
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${pkgs.coreutils}/bin/install -d -o restic -g restic -m 0700 ${dataDir}";
            };
          };

          restic-rest-server = {
            requires = [ "restic-repos-dir.service" ];
            after = [ "restic-repos-dir.service" ];
            unitConfig.RequiresMountsFor = mountPoint;
          };

          backup-age = {
            description = "Publish the newest snapshot time of every backup repository";
            serviceConfig = {
              Type = "oneshot";
              User = "restic";
              Group = "restic";
              ProtectSystem = "strict";
              ProtectHome = true;
              PrivateTmp = true;
              NoNewPrivileges = true;
              ReadOnlyPaths = [ mountPoint ];
              ReadWritePaths = [ textfileDir ];
            };
            path = [
              pkgs.coreutils
              pkgs.findutils
              pkgs.util-linux
            ];
            script = ''
              out=${textfileDir}/backup-age.prom
              tmp=$(mktemp ${textfileDir}/.backup-age.XXXXXX)
              {
                echo "# HELP homelab_backup_newest_snapshot_seconds Modification time of the newest snapshot in a repository, 0 when unknown."
                echo "# TYPE homelab_backup_newest_snapshot_seconds gauge"
                for repo in ${lib.escapeShellArgs (backupClients lib)}; do
                  newest=0
                  if mountpoint -q ${mountPoint}; then
                    newest=$(find ${dataDir}/"$repo"/snapshots -type f -printf '%T@\n' 2>/dev/null | sort -n | tail -n 1 | cut -d. -f1)
                  fi
                  echo "homelab_backup_newest_snapshot_seconds{repository=\"$repo\"} ''${newest:-0}"
                done
              } > "$tmp"
              chmod 0644 "$tmp"
              mv "$tmp" "$out"
            '';
          };
        };

        tmpfiles.rules = [ "d ${textfileDir} 0755 restic restic -" ];

        timers.backup-age = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "2m";
            OnUnitActiveSec = "15m";
          };
        };
      };
    };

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
    in
    {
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
          description = "Shell run as root before every backup, e.g. to snapshot a database into a backed-up path.";
        };
      };

      config = {
        sops.secrets = {
          restic_password = { };
          restic_rest_env = { };
        };

        services.restic.backups.${job} = {
          repository = "rest:https://backup.${server}/${job}/";
          passwordFile = config.sops.secrets.restic_password.path;
          environmentFile = config.sops.secrets.restic_rest_env.path;
          initialize = true;
          inherit (cfg) paths exclude;
          backupPrepareCommand = lib.mkIf (cfg.prepare != "") ''
            #!${pkgs.runtimeShell}
            set -euo pipefail
            ${cfg.prepare}
          '';
          timerConfig = {
            OnCalendar = "03:30";
            Persistent = true;
            RandomizedDelaySec = "30m";
          };
        };

        systemd.services."restic-backups-${job}" = lib.mkIf config.services.restic.server.enable {
          wants = [
            "nginx.service"
            "restic-rest-server.service"
          ];
          after = [
            "nginx.service"
            "restic-rest-server.service"
          ];
        };
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      servers = lib.filterAttrs (
        _: host: host.config.services.restic.server.enable
      ) self.nixosConfigurations;

      problems =
        host: c:
        let
          server = c.services.restic.server;
          unit = c.systemd.services.restic-rest-server;
          execStart = unit.serviceConfig.ExecStart;
          at = "${host}: restic rest-server";
          writer = c.systemd.services.backup-age.serviceConfig;
        in
        lib.optional (!server.appendOnly) "${at} is not append-only"
        ++ lib.optional (
          !server.privateRepos && !lib.hasInfix "--private-repos" execStart
        ) "${at} does not use private repos"
        ++ lib.optional (
          !lib.hasPrefix "127.0.0.1:" server.listenAddress
        ) "${at} does not listen on loopback"
        ++ lib.optional (server.dataDir != dataDir) "${at} keeps data outside ${dataDir}"
        ++ lib.optional (
          !lib.elem mountPoint (lib.toList (unit.unitConfig.RequiresMountsFor or [ ]))
        ) "${at} does not require ${mountPoint}"
        ++ lib.optional c.users.users.restic.createHome "${at}: the restic user creates its home"
        ++ lib.optional (lib.any (lib.hasInfix dataDir) c.systemd.tmpfiles.rules) "${at}: tmpfiles write under ${dataDir}"
        ++ lib.optional (writer.User or null != "restic") "${host}: backup-age does not run as restic"
        ++ lib.optional (
          writer.ReadOnlyPaths or [ ] != [ mountPoint ] || writer.ProtectSystem or null != "strict"
        ) "${host}: backup-age can write to ${mountPoint}"
        ++ lib.optional (
          lib.hasPrefix "/home" textfileDir || lib.hasPrefix mountPoint textfileDir
        ) "${host}: the textfile directory is under /home or ${mountPoint}"
        ++ lib.optional (
          !lib.elem "--collector.textfile.directory=${textfileDir}" c.services.prometheus.exporters.node.extraFlags
        ) "${host}: the node exporter does not read ${textfileDir}";

      failures = lib.concatLists (lib.mapAttrsToList (host: h: problems host h.config) servers);
    in
    {
      checks.backup-server =
        if failures == [ ] then
          pkgs.runCommand "backup-server" { } "touch $out"
        else
          throw "backup-server check failed:\n${lib.concatStringsSep "\n" failures}";
    };
}
