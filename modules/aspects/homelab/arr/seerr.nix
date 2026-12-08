{ self, ... }:
let
  uid = 905;
in
{
  flake.modules.nixos.homelab-seerr =
    { config, lib, ... }:
    let
      cfg = config.services.seerr;
      origin = "http://127.0.0.1:${toString cfg.port}";
    in
    {
      imports = [ self.modules.nixos.homelab-backup-client ];

      homelab.backup = {
        paths = [ cfg.configDir ];
        exclude = map (entry: "${cfg.configDir}/${entry}") [
          "logs"
          "cache"
          "anime-list.xml"
        ];
        sqlite.seerr = {
          path = "${cfg.configDir}/db/db.sqlite3";
          user = "seerr";
        };
      };

      users = {
        users.seerr = {
          inherit uid;
          isSystemUser = true;
          group = "seerr";
        };
        groups.seerr.gid = uid;
      };

      services = {
        seerr = {
          enable = true;
          configDir = "/var/lib/seerr";
        };

        nginx.virtualHosts."seerr.${config.homelab.domain}".locations."/" = {
          proxyPass = origin;
          proxyWebsockets = true;
          extraConfig = config.homelab.privateClientsOnly;
        };
      };

      systemd.services.seerr = {
        environment.HOST = "127.0.0.1";
        serviceConfig = {
          DynamicUser = lib.mkForce false;
          User = "seerr";
          Group = "seerr";
          StateDirectoryMode = "0700";
          UMask = "0077";
          CapabilityBoundingSet = "";
          PrivateUsers = true;
          ProtectProc = "invisible";
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
          ];
          RestrictNamespaces = true;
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
