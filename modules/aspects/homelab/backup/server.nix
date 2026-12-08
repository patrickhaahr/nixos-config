{ self, ... }:
let
  inherit (import ./_shared.nix { inherit self; })
    mountPoint
    dataDir
    textfileDir
    fullPercent
    sftpMatch
    backupClients
    nodeJob
    hostRules
    rule
    ;
  listenAddress = "127.0.0.1:8000";
  staleHours = 26;
  maintenanceKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDKb2B/gr2il3y8/lD/n3EQ+5UI92oNwsf3tww5HaJji nika-backup-maintenance";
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
      watched = lib.filterAttrs (
        name: host:
        name != config.networking.hostName && host.config.services.prometheus.exporters.node.enable
      ) self.nixosConfigurations;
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
        openssh.authorizedKeys.keys = [ "restrict ${maintenanceKey}" ];
      };

      services = {
        openssh = {
          settings.AllowUsers = [ "restic" ];
          extraConfig = lib.mkAfter sftpMatch;
        };

        restic.server = {
          enable = true;
          inherit dataDir listenAddress;
          appendOnly = true;
          htpasswd-file = config.sops.secrets.restic_htpasswd.path;
          extraFlags = [ "--private-repos" ];
        };

        prometheus = {
          exporters.node.extraFlags = [ "--collector.textfile.directory=${textfileDir}" ];
          scrapeConfigs = lib.mapAttrsToList (host: h: {
            job_name = nodeJob host;
            scheme = "https";
            static_configs = [ { targets = [ "node-exporter.${h.config.homelab.domain}:443" ]; } ];
          }) watched;
        };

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
              ]
              ++ lib.concatLists (lib.mapAttrsToList (host: h: hostRules lib host h.config) watched);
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
}
