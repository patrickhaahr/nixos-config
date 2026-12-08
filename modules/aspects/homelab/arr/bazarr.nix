{ self, ... }:
let
  shared = import ./_shared.nix { inherit self; };
  uid = 904;
in
{
  flake.modules.nixos.homelab-bazarr =
    { config, pkgs, ... }:
    let
      cfg = config.services.bazarr;
      origin = "http://127.0.0.1:${toString cfg.listenPort}";
    in
    {
      imports = with self.modules.nixos; [
        homelab-backup-client
        (shared.mediaWriter "bazarr")
      ];

      homelab.backup = {
        paths = [ cfg.dataDir ];
        exclude = map (dir: "${cfg.dataDir}/${dir}") [
          "log"
          "backup"
          "cache"
        ];
        sqlite.bazarr = {
          path = "${cfg.dataDir}/db/bazarr.db";
          inherit (cfg) user;
        };
      };

      users.users.bazarr.uid = uid;

      services = {
        bazarr = {
          enable = true;
          group = "media";
          package = pkgs.bazarr.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./bazarr-jellyfin-media-folders.patch ];
          });
        };

        nginx.virtualHosts."bazarr.${config.homelab.domain}".locations."/" = {
          proxyPass = origin;
          proxyWebsockets = true;
          extraConfig = config.homelab.privateClientsOnly;
        };
      };

      systemd.services.bazarr = {
        environment = {
          DYNACONF_general__ip = ''@json "127.0.0.1"'';
          DYNACONF_auth__type = ''@json "form"'';
        };
        serviceConfig = {
          CapabilityBoundingSet = "";
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ReadWritePaths = [
            cfg.dataDir
            config.homelab.mediaTree
          ];
          ProtectHome = true;
          ProtectClock = true;
          ProtectKernelLogs = true;
          PrivateTmp = true;
          PrivateDevices = true;
          PrivateUsers = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          RestrictSUIDSGID = true;
          RemoveIPC = true;
          ProtectHostname = true;
          ProtectProc = "invisible";
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
          ];
          RestrictNamespaces = true;
          RestrictRealtime = true;
          LockPersonality = true;
          SystemCallArchitectures = "native";
          SystemCallFilter = [
            "@system-service"
            "~@privileged"
            "~@debug"
            "~@mount"
          ];
        };
      };
    };
}
