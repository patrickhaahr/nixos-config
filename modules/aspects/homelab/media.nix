{ self, ... }:
let
  mediaTree = "/mnt/hdd/media";
  sentinelName = ".media-online";
  nfsPort = 2049;
in
{
  flake.modules.nixos.homelab-media-host =
    {
      config,
      lib,
      pkgs,
      utils,
      ...
    }:
    let
      disk = dirOf mediaTree;
      diskMount = "${utils.escapeSystemdPath disk}.mount";
      clients = [
        "zaza"
        "nika"
      ];
      setgidDirectory.d = {
        mode = "2775";
        group = "media";
      };
    in
    {
      key = "homelab-media-host";

      options.homelab.mediaTree = lib.mkOption {
        type = lib.types.path;
        default = mediaTree;
        readOnly = true;
        description = "Media tree on the media host: what it exports, and where its `media` group writes.";
      };

      options.homelab.mediaWriters = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Services that write into the media tree as group `media`: each requires the tree and writes with umask 0002.";
      };

      config = {
        users.groups.media.gid = 910;

        systemd.tmpfiles.settings.media-tree = {
          ${mediaTree} = setgidDirectory;
          "${mediaTree}/${sentinelName}".f = { };
        }
        // lib.genAttrs (map (name: "${mediaTree}/${name}") [
          "shows"
          "movies"
          "books"
          "downloads"
          "temp"
        ]) (_: setgidDirectory);

        services.nfs = {
          server = {
            enable = true;
            exports.${mediaTree} = lib.genAttrs clients (_: [
              "ro"
              "sec=sys"
              "root_squash"
              "all_squash"
              "no_subtree_check"
              "fsid=1"
              "mp=${disk}"
            ]);
          };
          settings = {
            nfsd = {
              vers3 = false;
              vers4 = true;
            };
            mountd.manage-gids = true;
          };
        };

        networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ nfsPort ];

        systemd.services = {
          media-tree = {
            description = "Media tree directories and the export's sentinel";
            wantedBy = [ diskMount ];
            bindsTo = [ diskMount ];
            after = [ diskMount ];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${config.systemd.package}/bin/systemd-tmpfiles --create --prefix=${mediaTree}";
            };
          };

          nfs-server = {
            wantedBy = [ diskMount ];
            bindsTo = [ diskMount ];
            onFailure = [ "nfs-server-retry.service" ];
            requires = [ "media-tree.service" ];
            after = [
              diskMount
              "media-tree.service"
            ];
            path = [
              pkgs.getent
              pkgs.nfs-utils
            ];
            preStart = lib.mkAfter ''
              for client in ${lib.escapeShellArgs clients}; do
                until getent ahosts "$client" > /dev/null; do
                  if (( SECONDS >= 60 )); then
                    echo "$client does not resolve; exporting to nobody rather than to part of the client list" >&2
                    exit 1
                  fi
                  sleep 1
                done
              done
              exportfs -r
            '';
          };

          nfs-server-retry = {
            description = "Start the NFS server again after a failed start";
            serviceConfig = {
              Type = "oneshot";
              ExecStartPre = "${pkgs.coreutils}/bin/sleep 15";
              ExecStart = "${config.systemd.package}/bin/systemctl start --no-block nfs-server.service";
            };
          };
        }
        // lib.genAttrs config.homelab.mediaWriters (_: {
          requires = [ "media-tree.service" ];
          after = [ "media-tree.service" ];
          unitConfig.RequiresMountsFor = [ mediaTree ];
          serviceConfig.UMask = lib.mkForce "0002";
        });
      };
    };

  flake.modules.nixos.homelab-media =
    { config, lib, ... }:
    let
      cfg = config.homelab.media;
    in
    {
      key = "homelab-media";

      options.homelab.media = {
        mountPoint = lib.mkOption {
          type = lib.types.path;
          default = "/mnt/media";
          readOnly = true;
          description = "Where clients mount the export, and where Jellyfin binds its libraries from.";
        };

        sentinel = lib.mkOption {
          type = lib.types.path;
          default = "${cfg.mountPoint}/${sentinelName}";
          readOnly = true;
          description = "File in the export's root that exists only while the HDD is mounted on the media host.";
        };
      };

      config.boot.kernelModules = [ "nfsv4" ];

      config.fileSystems.${cfg.mountPoint} = {
        device = "lili:${mediaTree}";
        fsType = "nfs4";
        options = [
          "nfsvers=4.2"
          "ro"
          "softerr"
          "timeo=50"
          "retrans=2"
          "retry=0"
          "nofail"
          "x-systemd.automount"
          "x-systemd.mount-timeout=35s"
          "x-systemd.after=tailscaled.service"
        ]
        ++ lib.optionals config.services.gvfs.enable [
          "x-gvfs-show"
          "x-gvfs-name=Media"
        ];
      };
    };

  perSystem =
    {
      lib,
      pkgs,
      ...
    }:
    let
      withHomelab =
        option:
        lib.filterAttrs (
          _: host: host.config ? homelab && host.config.homelab ? ${option}
        ) self.nixosConfigurations;

      clientProblems =
        host: hostConfig:
        let
          mount = hostConfig.fileSystems.${hostConfig.homelab.media.mountPoint};
          lacks = option: !(lib.elem option mount.options);
        in
        lib.optional (lacks "ro") "${host}: media mount is not read-only"
        ++ lib.optional (lacks "nofail") "${host}: media mount is not nofail"
        ++ lib.optional (
          hostConfig.security.lockKernelModules && !(lib.elem "nfsv4" hostConfig.boot.kernelModules)
        ) "${host}: kernel modules lock before nfsv4 loads";

      hostProblems =
        host: hostConfig:
        let
          at = "${host}: media export";
          tree = hostConfig.homelab.mediaTree;
          disk = dirOf tree;
          diskMount = "${lib.replaceStrings [ "/" ] [ "-" ] (lib.removePrefix "/" disk)}.mount";
          words = text: lib.filter (word: word != "") (lib.splitString " " text);
          grants = lib.concatMap (
            line:
            map (
              grant:
              let
                parts = builtins.match "([^(]+)\\((.*)\\)" grant;
              in
              {
                path = lib.head (words line);
                client = lib.head parts;
                options = lib.splitString "," (lib.last parts);
              }
            ) (lib.tail (words line))
          ) (lib.filter (line: line != "") (lib.splitString "\n" hostConfig.services.nfs.server.exports));
          exportedTo = lib.sort lib.lessThan (map (grant: grant.client) grants);
          nfsd = hostConfig.services.nfs.settings.nfsd or { };
          inherit (hostConfig.networking) firewall;
          openOn = lib.attrNames (
            lib.filterAttrs (_: interface: lib.elem nfsPort interface.allowedTCPPorts) firewall.interfaces
          );
        in
        lib.optional (
          exportedTo != [
            "nika"
            "zaza"
          ]
        ) "${at} lists ${builtins.toJSON exportedTo}, not zaza and nika alone"
        ++ lib.optional (lib.any (grant: grant.path != tree) grants) "${at} covers more than ${tree}"
        ++ lib.concatMap (
          grant:
          map (option: "${at} to ${grant.client} lacks ${option}") (
            lib.subtractLists grant.options [
              "ro"
              "root_squash"
              "fsid=1"
              "mp=${disk}"
            ]
          )
        ) grants
        ++ lib.optional ((nfsd.vers3 or true) || !(nfsd.vers4 or false)) "${at} is not NFSv4 only"
        ++ lib.optional (
          lib.elem nfsPort firewall.allowedTCPPorts || openOn != [ "tailscale0" ]
        ) "${at}: port ${toString nfsPort} is open beyond tailscale0"
        ++ lib.optional (
          !(hostConfig.fileSystems ? ${disk})
          || !(lib.elem diskMount hostConfig.systemd.services.nfs-server.bindsTo)
        ) "${at}: nfs-server does not require the mount at ${disk}"
        ++ lib.concatMap (
          name:
          let
            unit = hostConfig.systemd.services.${name};
          in
          lib.optional (
            unit.serviceConfig.Group or null != "media" || unit.serviceConfig.UMask or null != "0002"
          ) "${host}: ${name} does not write as group media with umask 0002"
          ++ lib.optional (
            !lib.elem tree (lib.toList (unit.unitConfig.RequiresMountsFor or [ ]))
            || !lib.elem "media-tree.service" unit.requires
          ) "${host}: ${name} does not require the media tree"
        ) hostConfig.homelab.mediaWriters;

      failures = lib.concatLists (
        lib.mapAttrsToList (host: h: clientProblems host h.config) (withHomelab "media")
        ++ lib.mapAttrsToList (host: h: hostProblems host h.config) (withHomelab "mediaTree")
      );
    in
    {
      checks = {
        homelab-media =
          if failures == [ ] then
            pkgs.runCommand "homelab-media" { } "touch $out"
          else
            throw "homelab-media check failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
