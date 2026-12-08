{ self, ... }:
let
  inherit (import ./_shared.nix { inherit self; })
    fullPercent
    backupClients
    ;
  zazaHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAfC9GnN2ZyH0nxl9xDUd1HqjNOgG7DPhiq9E6JWmI+I";
in
{
  flake.modules.nixos.homelab-backup-maintenance =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      server = self.nixosConfigurations.zaza.config.homelab.domain;
      repositories = backupClients lib;
      password = repo: config.sops.secrets."restic_${repo}_password".path;
      secrets = config.sops.secrets;
      copyRoot = config.dataDisks.partitions.backup.mountPoint;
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
}
