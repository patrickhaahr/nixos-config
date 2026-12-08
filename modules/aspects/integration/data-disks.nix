{ self, ... }:
let
  stateMarker = path: "${path}/.migrated";
  stateGate = name: "data-disks-state-${name}";
in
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
      mountUnit = path: "${utils.escapeSystemdPath path}.mount";
      stateSource = name: s: "${cfg.${s.disk}.mountPoint}/state/${name}";

      lockUnit = what: dir: {
        description = "Lock the empty ${what} mountpoint while nothing is mounted";
        wantedBy = [ "local-fs.target" ];
        before = [ (mountUnit dir) ];
        unitConfig = {
          DefaultDependencies = false;
          RequiresMountsFor = dirOf dir;
        };
        path = [
          pkgs.coreutils
          pkgs.e2fsprogs
          pkgs.util-linux
        ];
        serviceConfig.Type = "oneshot";
        script = ''
          dir=${lib.escapeShellArg dir}
          mkdir -p "$dir"
          if mountpoint -q "$dir"; then
            echo "$dir is mounted, not locking"
          elif [ -n "$(ls -A "$dir")" ]; then
            echo "$dir is not empty, not locking"
          else
            chattr +i "$dir"
          fi
        '';
      };
    in
    {
      imports = [ self.modules.nixos.sops ];

      options.dataDisks = {
        partitions = lib.mkOption {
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
                  fsType = lib.mkOption {
                    type = lib.types.str;
                    default = "btrfs";
                  };
                  owner = lib.mkOption {
                    type = lib.types.str;
                    default = "root";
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

        state = lib.mkOption {
          default = { };
          description = "Service state kept on a data disk: `<disk>/state/<name>` is bind-mounted onto `path`, and `units` start only once it is mounted and holds the migrated marker.";
          type = lib.types.attrsOf (
            lib.types.submodule (
              { name, ... }:
              {
                options = {
                  disk = lib.mkOption { type = lib.types.enum (lib.attrNames cfg); };
                  path = lib.mkOption {
                    type = lib.types.path;
                    default = "/var/lib/${name}";
                  };
                  units = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = [ name ];
                  };
                };
              }
            )
          );
        };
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

        fileSystems =
          lib.mapAttrs' (
            name: p:
            lib.nameValuePair p.mountPoint {
              device = "/dev/mapper/${name}";
              inherit (p) fsType;
              options = [
                "noatime"
                "nofail"
                "x-systemd.device-timeout=15s"
              ]
              ++ p.options;
            }
          ) cfg
          // lib.mapAttrs' (
            name: s:
            lib.nameValuePair s.path {
              device = stateSource name s;
              fsType = "none";
              depends = [ cfg.${s.disk}.mountPoint ];
              options = [
                "bind"
                "nofail"
                "x-systemd.before=systemd-tmpfiles-setup.service"
              ];
            }
          ) config.dataDisks.state;

        systemd.services = lib.mkMerge [
          (lib.mapAttrs' (
            name: p: lib.nameValuePair "data-disks-lock-${name}" (lockUnit name p.mountPoint)
          ) cfg)
          (lib.mapAttrs' (
            name: p:
            lib.nameValuePair "data-disks-own-${name}" {
              description = "Give ${p.owner} the ${name} filesystem";
              wantedBy = [ (mountUnit p.mountPoint) ];
              requires = [ (mountUnit p.mountPoint) ];
              after = [ (mountUnit p.mountPoint) ];
              serviceConfig = {
                Type = "oneshot";
                ExecStart = "${pkgs.coreutils}/bin/chown ${p.owner}: ${p.mountPoint}";
              };
            }
          ) cfg)
          (lib.mapAttrs' (
            name: s: lib.nameValuePair "data-disks-lock-state-${name}" (lockUnit "${name} state" s.path)
          ) config.dataDisks.state)
          (lib.mapAttrs' (
            name: s:
            lib.nameValuePair (stateGate name) {
              description = "Re-apply tmpfiles rules under ${name}'s state on ${s.disk}";
              unitConfig = {
                RequiresMountsFor = [ s.path ];
                ConditionPathExists = [ (stateMarker s.path) ];
              };
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
                ExecStart = "${config.systemd.package}/bin/systemd-tmpfiles --create --prefix=${s.path}";
              };
            }
          ) config.dataDisks.state)
          (lib.mkMerge (
            lib.concatLists (
              lib.mapAttrsToList (
                name: s:
                map (unit: {
                  ${unit} = {
                    requires = [ "${stateGate name}.service" ];
                    after = [ "${stateGate name}.service" ];
                    unitConfig = {
                      RequiresMountsFor = [ s.path ];
                      ConditionPathExists = [ (stateMarker s.path) ];
                    };
                  };
                }) s.units
              ) config.dataDisks.state
            )
          ))
        ];
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      hosts = lib.filterAttrs (_: host: host.config ? dataDisks) self.nixosConfigurations;

      partitionProblems =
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
            in
            lib.optional (!lib.hasInfix " ${keyfile} " entry) "${at}: crypttab lacks the sops keyfile"
            ++ lib.optional (!lib.hasInfix "nofail" entry) "${at}: crypttab entry is not nofail"
            ++ lib.optional inInitrd "${at}: unlocked in initrd"
            ++ lib.optional (
              mountedAt == null || !(lib.elem "nofail" mountedAt.options)
            ) "${at}: mount is missing or not nofail"
          ) hostConfig.dataDisks.partitions
        );

      stateProblems =
        host: hostConfig:
        let
          inherit (hostConfig.dataDisks) state partitions;
          services = hostConfig.systemd.services;
          gated =
            path: unit: lib.elem (stateMarker path) (lib.toList (unit.unitConfig.ConditionPathExists or [ ]));
          stateDirs =
            unit:
            map (dir: "/var/lib/${dir}") (
              lib.filter (dir: dir != "") (
                lib.splitString " " (toString (lib.toList (unit.serviceConfig.StateDirectory or [ ])))
              )
            );
          under = path: dir: dir == path || lib.hasPrefix "${path}/" dir;

          perState = lib.concatLists (
            lib.mapAttrsToList (
              name: s:
              let
                at = "${host}: data-disks.state.${name}";
                bind = hostConfig.fileSystems.${s.path} or null;
                hasOption = option: bind != null && lib.elem option bind.options;
                diskMount = partitions.${s.disk}.mountPoint;
                unitProblems =
                  unitName:
                  let
                    unit = services.${unitName} or null;
                    user = unit.serviceConfig.User or "root";
                    group = unit.serviceConfig.Group or "root";
                    uat = "${at}: ${unitName}.service";
                  in
                  if unit == null || !(unit.serviceConfig ? ExecStart || unit.script != "") then
                    [ "${uat} is not a defined service" ]
                  else
                    lib.optional (
                      !lib.elem s.path (lib.toList (unit.unitConfig.RequiresMountsFor or [ ]))
                    ) "${uat} does not require its state mount"
                    ++ lib.optional (!gated s.path unit) "${uat} does not require the migrated marker"
                    ++ lib.optional (unit.serviceConfig.DynamicUser or false) "${uat} runs as a dynamic user"
                    ++ lib.optional (
                      user != "root" && (hostConfig.users.users.${user}.uid or null) == null
                    ) "${uat} runs as ${user}, which has no fixed uid"
                    ++ lib.optional (
                      group != "root" && (hostConfig.users.groups.${group}.gid or null) == null
                    ) "${uat} runs as group ${group}, which has no fixed gid";
              in
              lib.optional (!hasOption "bind") "${at}: ${s.path} is not a bind mount"
              ++ lib.optional (!hasOption "nofail") "${at}: bind mount is not nofail"
              ++ lib.optional (
                bind != null && !lib.elem diskMount bind.depends
              ) "${at}: bind mount does not require ${diskMount}"
              ++ lib.concatMap unitProblems s.units
            ) state
          );

          ungated = lib.concatLists (
            lib.mapAttrsToList (
              unitName: unit:
              map (s: "${host}: ${unitName}.service keeps state under ${s.path} without its marker") (
                lib.filter (s: lib.any (under s.path) (stateDirs unit) && !gated s.path unit) (lib.attrValues state)
              )
            ) (lib.optionalAttrs (state != { }) services)
          );
        in
        perState ++ ungated;

      failures = lib.concatLists (
        lib.mapAttrsToList (host: h: partitionProblems host h.config ++ stateProblems host h.config) hosts
      );
    in
    {
      checks = {
        data-disks =
          if failures == [ ] then
            pkgs.runCommand "data-disks" { } "touch $out"
          else
            throw "data-disks check failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
