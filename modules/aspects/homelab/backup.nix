{ self, ... }:
let
  mountPoint = "/mnt/backup";
  dataDir = "${mountPoint}/repos";
  listenAddress = "127.0.0.1:8000";
  textfileDir = "/var/lib/node-exporter-textfile";
  staleHours = 26;
  fullPercent = 90;
  copyRoot = "/mnt/backup";
  maintenanceKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDKb2B/gr2il3y8/lD/n3EQ+5UI92oNwsf3tww5HaJji nika-backup-maintenance";
  zazaHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAfC9GnN2ZyH0nxl9xDUd1HqjNOgG7DPhiq9E6JWmI+I";
  sftpMatch = ''
    Match User restic
      ChrootDirectory ${mountPoint}
      ForceCommand internal-sftp -u 0077
      AuthenticationMethods publickey
      PermitTTY no
      PermitTunnel no
      AllowTcpForwarding no
      AllowAgentForwarding no
      X11Forwarding no
  '';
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
  flake.modules.nixos = {
    homelab-backup-server =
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

    homelab-backup-client =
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
            extraBackupArgs = [ "--retry-lock=30m" ];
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

    homelab-backup-maintenance =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        server = self.nixosConfigurations.zaza.config.homelab.domain;
        repositories = lib.unique (backupClients lib ++ [ "lili" ]);
        password = repo: config.sops.secrets."restic_${repo}_password".path;
        secrets = config.sops.secrets;
      in
      {
        imports = [ self.modules.nixos.sops ];

        sops.secrets = lib.genAttrs (
          map (repo: "restic_${repo}_password") repositories
          ++ [
            "backup_maintenance_ssh_key"
            "backup_maintenance_ping_url"
          ]
        ) (_: { });

        programs.ssh.knownHosts.zaza = {
          hostNames = [ "zaza" ];
          publicKey = zazaHostKey;
        };

        systemd = {
          services.backup-maintenance = {
            description = "Prune and check every backup repository on zaza and copy it to ${copyRoot}";
            after = [ "network-online.target" ];
            wants = [ "network-online.target" ];
            unitConfig = {
              RequiresMountsFor = copyRoot;
              ConditionPathIsMountPoint = copyRoot;
            };
            path = [
              pkgs.restic
              pkgs.openssh
              pkgs.jq
              pkgs.coreutils
              pkgs.curl
            ];
            serviceConfig = {
              Type = "oneshot";
              CacheDirectory = "backup-maintenance";
            };
            environment.RESTIC_CACHE_DIR = "/var/cache/backup-maintenance";
            script = ''
              set -uo pipefail
              sftp="ssh -i ${secrets.backup_maintenance_ssh_key.path} -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes restic@zaza -s sftp"
              keep=(--group-by host --keep-within-daily 7d --keep-within-weekly 1m --keep-within-monthly 1y)
              subset="$(( (10#$(date +%V) - 1) % 20 + 1 ))/20"
              run() { restic -o sftp.command="$sftp" --retry-lock 30m "$@"; }

              maintain() {
                local repo=$1 pass=$2
                local src=sftp:restic@zaza:/repos/$repo dst=${copyRoot}/$repo
                export RESTIC_PASSWORD_FILE=$pass
                run -r "$src" unlock || return 1
                newest=$(run -r "$src" snapshots --json | jq -r '.[].time' | while read -r t; do date -d "$t" +%s; done | sort -n | tail -n 1)
                if (( ''${newest:-0} > $(date +%s) + 86400 )); then
                  echo "$repo has a snapshot dated in the future; not pruning or copying it"
                  return 1
                fi
                run -r "$src" forget --prune "''${keep[@]}" || return 1
                run -r "$src" check --read-data-subset="$subset" || return 1
                if [[ ! -e $dst/config ]]; then
                  run -r "$dst" init --from-repo "$src" --from-password-file "$pass" --copy-chunker-params || return 1
                fi
                run -r "$dst" unlock || return 1
                run -r "$dst" copy --from-repo "$src" --from-password-file "$pass" || return 1
                run -r "$dst" forget --prune "''${keep[@]}" || return 1
                run -r "$dst" check --read-data-subset="$subset"
              }

              failed=()
              ${lib.concatMapStrings (repo: ''
                maintain ${repo} ${password repo} || failed+=(${repo})
              '') repositories}

              used=$(df --output=pcent ${copyRoot} | tail -n 1 | tr -dc 0-9)
              if (( used > ${toString fullPercent} )); then
                curl -fsS -m 10 -H "Title: nika's backup copy is ''${used}% full" -H "Priority: high" \
                  -d "${copyRoot} on nika is over ${toString fullPercent}% full." https://ntfy.${server}/homelab || failed+=(ntfy)
              fi

              ping=$(cat ${secrets.backup_maintenance_ping_url.path})
              if (( ''${#failed[@]} )); then
                curl -fsS -m 10 --retry 3 -o /dev/null -d "failed: ''${failed[*]}" "$ping/fail"
                exit 1
              fi
              curl -fsS -m 10 --retry 3 -o /dev/null "$ping"
            '';
          };

          timers.backup-maintenance = {
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnCalendar = "weekly";
              Persistent = true;
              RandomizedDelaySec = "1h";
            };
          };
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
          ssh = c.services.openssh;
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
        ) "${host}: the node exporter does not read ${textfileDir}"
        ++ lib.optional (
          !lib.elem "restic" ssh.settings.AllowUsers || !lib.hasInfix sftpMatch ssh.extraConfig
        ) "${host}: restic is not an SFTP-only user chrooted to ${mountPoint}";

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
