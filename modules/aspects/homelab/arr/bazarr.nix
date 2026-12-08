{ self, ... }:
let
  shared = import ./_shared.nix { inherit self; };
  uid = 904;
in
{
  flake.modules.nixos.homelab-bazarr =
    { config, ... }:
    let
      cfg = config.services.bazarr;
      origin = "http://127.0.0.1:${toString cfg.listenPort}";
    in
    {
      imports = with self.modules.nixos; [
        homelab-backup-client
        homelab-media-host
      ];

      homelab.mediaWriters = [ "bazarr" ];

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
        serviceConfig = shared.hardening // {
          ProtectSystem = "strict";
          ReadWritePaths = [
            cfg.dataDir
            config.homelab.mediaTree
          ];
        };
      };
    };
}
