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
        };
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
        host = lib.mkOption {
          type = lib.types.str;
          default = "lili";
          description = "MagicDNS name of the host that exports the media tree.";
        };

        exportPath = lib.mkOption {
          type = lib.types.path;
          default = mediaTree;
          description = "Media tree on the media host.";
        };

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
        device = "${cfg.host}:${cfg.exportPath}";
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
      system,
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
        ) "${at}: nfs-server does not require the mount at ${disk}";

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
      }
      // lib.optionalAttrs (system == "x86_64-linux") {
        homelab-media-vm = pkgs.testers.runNixOSTest {
          name = "homelab-media";

          nodes = {
            lili =
              { lib, ... }:
              {
                imports = [ self.modules.nixos.homelab-media-host ];

                virtualisation = {
                  emptyDiskImages = [ 256 ];
                  fileSystems.${dirOf mediaTree} = {
                    device = "/dev/vdb";
                    fsType = "ext4";
                    autoFormat = true;
                    options = [ "nofail" ];
                  };
                };

                networking = {
                  extraHosts = lib.mkForce "";
                  firewall.interfaces.eth1.allowedTCPPorts = [ nfsPort ];
                };

                systemd.tmpfiles.rules = [ "f /run/magicdns" ];
                services.dnsmasq = {
                  enable = true;
                  settings = {
                    no-resolv = true;
                    no-hosts = true;
                    addn-hosts = "/run/magicdns";
                  };
                };
              };

            zaza.boot.supportedFilesystems = [ "nfs" ];
            intruder.boot.supportedFilesystems = [ "nfs" ];
          };

          testScript =
            { nodes, ... }:
            ''
              import re

              names = "${nodes.zaza.networking.primaryIPAddress} zaza\n192.168.1.250 nika\n"

              def magicdns(hosts):
                  lili.succeed(f"printf '{hosts}' > /run/magicdns", "systemctl kill -s HUP dnsmasq.service")

              def exports():
                  return lili.succeed("exportfs -s").strip().splitlines()

              start_all()

              with subtest("a cold boot before the client names resolve exports nothing"):
                  lili.wait_for_unit("media-tree.service")
                  lili.wait_for_unit("nfs-mountd.service")
                  lili.wait_until_succeeds("journalctl -b -u nfs-server.service | grep -qi resolve")
                  assert exports() == [], exports()

              with subtest("once the names resolve, the export appears with nobody re-exporting"):
                  magicdns(names)
                  lili.wait_until_succeeds("systemctl is-active nfs-server.service")
                  granted = exports()
                  assert len(granted) == 2, granted
                  for client in ["zaza", "nika"]:
                      assert any(re.match(rf"${mediaTree}\s+{client}\(", grant) for grant in granted), granted
                  versions = lili.succeed("cat /proc/fs/nfsd/versions").split()
                  assert "-3" in versions and "+4.2" in versions, versions

              with subtest("a listed client reads the tree and can change nothing"):
                  zaza.wait_for_unit("multi-user.target")
                  zaza.succeed("mkdir /mnt", "mount -t nfs4 -o nfsvers=4.2 lili:${mediaTree} /mnt")
                  zaza.succeed("test -e /mnt/${sentinelName}")
                  zaza.fail("touch /mnt/shows/new")
                  lili.succeed("install -m 600 -o 1000 /dev/null ${mediaTree}/owner-only")
                  zaza.fail("setpriv --reuid 1000 --regid 1000 --clear-groups cat /mnt/owner-only")

              with subtest("a host that is not listed is refused"):
                  intruder.wait_for_unit("multi-user.target")
                  intruder.succeed("mkdir /mnt")
                  refusal = intruder.fail("mount -t nfs4 -o nfsvers=4.2 lili:${mediaTree} /mnt 2>&1")
                  assert "access denied" in refusal, refusal

              with subtest("the tree is setgid media and keeps its owner"):
                  lili.succeed(
                      "chown 1000:root ${mediaTree}/shows",
                      "chmod 755 ${mediaTree}/shows",
                      "systemd-tmpfiles --create --prefix=${mediaTree}",
                  )
                  assert lili.succeed("stat -c '%u %G %a' ${mediaTree}/shows").strip() == "1000 media 2775"

              with subtest("a client that stops resolving keeps the server down until it resolves again"):
                  magicdns("")
                  lili.succeed("systemctl restart --no-block nfs-server.service")
                  lili.wait_until_succeeds("journalctl -b -u nfs-server.service | grep -q 'does not resolve'")
                  assert exports() == [], exports()
                  magicdns(names)
                  lili.wait_until_succeeds("systemctl is-active nfs-server.service")
                  assert len(exports()) == 2, exports()

              with subtest("without the disk the server stops, and it returns with the disk"):
                  lili.succeed("systemctl stop ${dirOf mediaTree}")
                  lili.fail("systemctl is-active nfs-server.service")
                  assert exports() == [], exports()
                  lili.succeed("systemctl start ${dirOf mediaTree}")
                  lili.wait_until_succeeds("systemctl is-active nfs-server.service")
                  zaza.wait_until_succeeds("test -e /mnt/${sentinelName}")
            '';
        };
      };
    };
}
