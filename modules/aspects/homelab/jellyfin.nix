{ self, ... }:
let
  port = 8096;
  libraries = [
    "shows"
    "movies"
    "books"
  ];
in
{
  flake.modules.nixos.homelab-jellyfin =
    {
      config,
      lib,
      pkgs,
      utils,
      ...
    }:
    let
      cfg = config.services.jellyfin;
      media = config.homelab.media;
      mediaMount = "${utils.escapeSystemdPath media.mountPoint}.mount";
      dbSnapshotDir = "/var/backup/jellyfin";
    in
    {
      imports = [
        self.modules.nixos.homelab-media
        self.modules.nixos.homelab-backup-client
      ];

      boot.kernelModules = [ "nvidia_uvm" ];

      homelab.backup = {
        paths = [
          cfg.dataDir
          dbSnapshotDir
        ];
        exclude = [
          "${cfg.dataDir}/data/jellyfin.db*"
          "${cfg.dataDir}/data/library.db*"
          "${cfg.dataDir}/data/SQLiteBackups"
          cfg.logDir
        ];
        prepare = ''
          rm -f ${dbSnapshotDir}/jellyfin.db.tmp
          ${pkgs.util-linux}/bin/runuser -u ${cfg.user} -- ${lib.getExe pkgs.sqlite} ${cfg.dataDir}/data/jellyfin.db \
            ".timeout 30000" "VACUUM INTO '${dbSnapshotDir}/jellyfin.db.tmp'"
          mv ${dbSnapshotDir}/jellyfin.db.tmp ${dbSnapshotDir}/jellyfin.db
        '';
      };

      services.jellyfin = {
        enable = true;
        hardwareAcceleration = {
          enable = true;
          type = "nvenc";
          device = "/dev/nvidia0";
        };
        forceEncodingConfig = true;
        transcoding = {
          enableHardwareEncoding = true;
          enableToneMapping = true;
          hardwareDecodingCodecs = {
            h264 = true;
            hevc = true;
            hevc10bit = true;
            mpeg2 = true;
            vc1 = true;
            vp8 = true;
            vp9 = true;
          };
          hardwareEncodingCodecs.hevc = true;
        };
      };

      systemd = {
        tmpfiles.rules = [ "d ${dbSnapshotDir} 0700 ${cfg.user} ${cfg.group} -" ];

        services = {
          jellyfin = {
            wantedBy = [ mediaMount ];
            bindsTo = [ mediaMount ];
            after = [ mediaMount ];
            path = [ pkgs.xmlstarlet ];
            preStart = lib.mkBefore ''
              network=${lib.escapeShellArg "${cfg.configDir}/network.xml"}
              if [[ -e $network ]]; then
                xmlstarlet ed -L \
                  -d '//LocalNetworkAddresses/*' -s '//LocalNetworkAddresses' -t elem -n string -v 127.0.0.1 \
                  -d '//KnownProxies/*' -s '//KnownProxies' -t elem -n string -v 127.0.0.1 \
                  -d '//LocalNetworkSubnets/*' \
                  -s '//LocalNetworkSubnets' -t elem -n string -v 100.64.0.0/10 \
                  -s '//LocalNetworkSubnets' -t elem -n string -v fd7a:115c:a1e0::/48 \
                  "$network"
              fi
              for options in ${lib.escapeShellArg cfg.dataDir}/root/default/*/options.xml; do
                if [[ -e $options ]]; then
                  xmlstarlet ed -L \
                    -u '//EnableRealtimeMonitor' -v false \
                    -u '//SaveLocalMetadata' -v false \
                    -u '//SaveSubtitlesWithMedia' -v false \
                    -u '//SaveLyricsWithMedia' -v false \
                    "$options"
                fi
              done
            '';
            serviceConfig = {
              DeviceAllow = [
                "char-nvidia rw"
                "char-nvidia-uvm rw"
              ];
              BindReadOnlyPaths = map (name: "${media.mountPoint}/${name}:/${name}") libraries;
              BindPaths = [
                "${cfg.dataDir}:/config"
                "${cfg.cacheDir}:/cache"
              ];
            };
          };

          jellyfin-media-watch = {
            description = "Stop Jellyfin while the media export is unreachable and start it when it returns";
            path = [
              pkgs.coreutils
              config.systemd.package
            ];
            serviceConfig = {
              Type = "oneshot";
              StateDirectory = "jellyfin-media-watch";
            };
            script = ''
              failures=$STATE_DIRECTORY/failures
              stopped=$STATE_DIRECTORY/stopped
              if timeout -s KILL 5 cat ${lib.escapeShellArg media.sentinel} >/dev/null 2>&1; then
                echo 0 > "$failures"
                if [[ -e $stopped ]]; then
                  rm "$stopped"
                  systemctl start jellyfin.service
                fi
              else
                count=$(( $(cat "$failures" 2>/dev/null || echo 0) + 1 ))
                echo "$count" > "$failures"
                if (( count >= 3 )) && systemctl is-active --quiet jellyfin.service; then
                  touch "$stopped"
                  systemctl stop jellyfin.service
                fi
              fi
            '';
          };
        };

        timers.jellyfin-media-watch = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "1m";
            OnUnitActiveSec = "20s";
            AccuracySec = "1s";
          };
        };
      };

      services.nginx.virtualHosts."jellyfin.haahr.me".locations."/" = {
        proxyPass = "http://127.0.0.1:${toString port}";
        proxyWebsockets = true;
        extraConfig = ''
          client_max_body_size 20M;
          proxy_buffering off;
        '';
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      hosts = lib.filterAttrs (_: host: host.config.services.jellyfin.enable) self.nixosConfigurations;

      problems =
        host: c:
        let
          at = "${host}: jellyfin";
          media = c.homelab.media;
          unit = c.systemd.services.jellyfin;
          mount = c.fileSystems.${media.mountPoint};
          binds = unit.serviceConfig.BindReadOnlyPaths or [ ];
          firewall = c.networking.firewall;
        in
        lib.optional (
          !lib.elem "${lib.replaceStrings [ "/" ] [ "-" ] (lib.removePrefix "/" media.mountPoint)}.mount" unit.bindsTo
        ) "${at} does not bind to the media mount"
        ++ lib.optional (
          !lib.elem "${lib.replaceStrings [ "/" ] [ "-" ] (lib.removePrefix "/" media.mountPoint)}.mount" unit.wantedBy
        ) "${at} does not start with the media mount"
        ++ lib.optional (
          !lib.elem "${c.services.jellyfin.dataDir}/data/jellyfin.db*" c.homelab.backup.exclude
        ) "${at}: the backup copies the live database"
        ++ lib.optional (!lib.elem "nofail" mount.options) "${at}: the media mount is not nofail"
        ++ lib.optional (
          map (name: "${media.mountPoint}/${name}:/${name}") libraries != binds
        ) "${at}: the libraries are not read-only binds"
        ++ lib.optional (
          lib.elem port firewall.allowedTCPPorts
          || lib.any (i: lib.elem port i.allowedTCPPorts) (lib.attrValues firewall.interfaces)
        ) "${at}: port ${toString port} is open in the firewall";

      failures = lib.concatLists (lib.mapAttrsToList (host: h: problems host h.config) hosts);
    in
    {
      checks.jellyfin =
        if failures == [ ] then
          pkgs.runCommand "jellyfin" { } "touch $out"
        else
          throw "jellyfin check failed:\n${lib.concatStringsSep "\n" failures}";
    };
}
