{ self, ... }:
{
  flake.modules.nixos.data-disks =
    {
      config,
      lib,
      pkgs,
      utils,
      ...
    }:
    let
      cfg = config.dataDisks.partitions;
      mounted = lib.filterAttrs (_: p: p.mount) cfg;
      mountUnit = p: "${utils.escapeSystemdPath p.mountPoint}.mount";
    in
    {
      imports = [ self.modules.nixos.sops ];

      options.dataDisks.partitions = lib.mkOption {
        default = { };
        type = lib.types.attrsOf (
          lib.types.submodule (
            { name, ... }:
            {
              options = {
                label = lib.mkOption {
                  type = lib.types.str;
                  default = "${config.networking.hostName}-${name}";
                };
                mountPoint = lib.mkOption { type = lib.types.path; };
                owner = lib.mkOption {
                  type = lib.types.str;
                  default = "root";
                };
                mount = lib.mkOption {
                  type = lib.types.bool;
                  default = true;
                };
                options = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                };
              };
            }
          )
        );
      };

      config = {
        sops.secrets = lib.mapAttrs' (name: _: lib.nameValuePair "${name}_disk_key" { }) cfg;

        environment.etc.crypttab.text = lib.concatLines (
          lib.mapAttrsToList (
            name: p:
            "${name} /dev/disk/by-partlabel/${p.label} ${
              config.sops.secrets."${name}_disk_key".path
            } luks,nofail,tries=1,x-systemd.device-timeout=15s"
          ) cfg
        );

        fileSystems = lib.mapAttrs' (
          name: p:
          lib.nameValuePair p.mountPoint {
            device = "/dev/mapper/${name}";
            fsType = "btrfs";
            options = [
              "noatime"
              "nofail"
              "x-systemd.device-timeout=15s"
            ]
            ++ p.options;
          }
        ) mounted;

        systemd.services =
          lib.mapAttrs' (
            name: p:
            lib.nameValuePair "data-disks-lock-${name}" {
              description = "Lock the empty ${name} mountpoint while nothing is mounted";
              wantedBy = [ "local-fs.target" ];
              before = [ (mountUnit p) ];
              unitConfig = {
                DefaultDependencies = false;
                RequiresMountsFor = dirOf p.mountPoint;
              };
              path = [
                pkgs.coreutils
                pkgs.e2fsprogs
                pkgs.util-linux
              ];
              serviceConfig.Type = "oneshot";
              script = ''
                dir=${lib.escapeShellArg p.mountPoint}
                mkdir -p "$dir"
                if mountpoint -q "$dir"; then
                  echo "$dir is mounted, not locking"
                elif [ -n "$(ls -A "$dir")" ]; then
                  echo "$dir is not empty, not locking"
                else
                  chattr +i "$dir"
                fi
              '';
            }
          ) mounted
          // lib.mapAttrs' (
            name: p:
            lib.nameValuePair "data-disks-own-${name}" {
              description = "Give ${p.owner} the ${name} filesystem";
              wantedBy = [ "multi-user.target" ];
              requires = [ (mountUnit p) ];
              after = [ (mountUnit p) ];
              serviceConfig = {
                Type = "oneshot";
                ExecStart = "${pkgs.coreutils}/bin/chown ${p.owner}: ${p.mountPoint}";
              };
            }
          ) mounted;
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      hosts = lib.filterAttrs (_: host: host.config ? dataDisks) self.nixosConfigurations;

      problems =
        host: hostConfig:
        lib.concatLists (
          lib.mapAttrsToList (
            name: p:
            let
              at = "${host}: data-disks.${name}";
              crypttab = hostConfig.environment.etc.crypttab.text;
              keyfile = hostConfig.sops.secrets."${name}_disk_key".path;
              entry = lib.findFirst (lib.hasPrefix "${name} ") "" (lib.splitString "\n" crypttab);
              inInitrd = lib.any (d: lib.hasInfix p.label (d.device or "")) (
                lib.attrValues hostConfig.boot.initrd.luks.devices
              );
              mountedAt = hostConfig.fileSystems.${p.mountPoint} or null;
              devHome = "${hostConfig.users.users.${p.owner}.home}/dev";
            in
            lib.optional (!lib.hasInfix " ${keyfile} " entry) "${at}: crypttab lacks the sops keyfile"
            ++ lib.optional (!lib.hasInfix "nofail" entry) "${at}: crypttab entry is not nofail"
            ++ lib.optional inInitrd "${at}: unlocked in initrd"
            ++ lib.optionals p.mount (
              lib.optional (
                mountedAt == null || !(lib.elem "nofail" mountedAt.options)
              ) "${at}: mount is missing or not nofail"
              ++ lib.optional (
                name == "dev" && p.mountPoint != devHome
              ) "${at}: mounts at ${p.mountPoint}, not ${devHome}"
            )
          ) hostConfig.dataDisks.partitions
        );

      failures = lib.concatLists (lib.mapAttrsToList (host: h: problems host h.config) hosts);
    in
    {
      checks.data-disks =
        if failures == [ ] then
          pkgs.runCommand "data-disks" { } "touch $out"
        else
          throw "data-disks check failed:\n${lib.concatStringsSep "\n" failures}";
    };
}
