{ self }:
rec {
  apps = [
    "sonarr"
    "radarr"
    "prowlarr"
  ];

  logExcludes = dataDir: [
    "${dataDir}/logs"
    "${dataDir}/logs.db*"
    "${dataDir}/Backups"
    "${dataDir}/MediaCover"
  ];

  mediaWriter =
    name:
    { config, lib, ... }:
    {
      imports = [ self.modules.nixos.homelab-media-host ];

      systemd.services.${name} = {
        requires = [ "media-tree.service" ];
        after = [ "media-tree.service" ];
        unitConfig.RequiresMountsFor = [ config.homelab.mediaTree ];
        serviceConfig.UMask = lib.mkForce "0002";
      };
    };

  servarr =
    {
      name,
      database,
      writesMedia ? false,
    }:
    { config, lib, ... }:
    let
      cfg = config.services.${name};
      secret = "${name}_env";
    in
    {
      imports =
        with self.modules.nixos;
        [
          homelab-backup-client
          sops
        ]
        ++ lib.optional writesMedia (mediaWriter name);

      homelab.backup = {
        paths = [ "/var/lib/${name}" ];
        exclude = logExcludes cfg.dataDir;
        sqlite.${name} = {
          path = "${cfg.dataDir}/${database}";
          user = config.systemd.services.${name}.serviceConfig.User;
        };
      };

      sops.secrets.${secret} = {
        sopsFile = ../../../../secrets/${config.networking.hostName}-arr.yaml;
        restartUnits = [ "${name}.service" ];
      };

      services = {
        ${name} = {
          enable = true;
          environmentFiles = [ config.sops.secrets.${secret}.path ];
          settings = {
            server.bindaddress = "127.0.0.1";
            auth = {
              method = "Forms";
              required = "Enabled";
            };
          };
        }
        // lib.optionalAttrs writesMedia { group = "media"; };

        nginx.virtualHosts."${name}.${config.homelab.domain}".locations."/" = {
          proxyPass = "http://127.0.0.1:${toString cfg.settings.server.port}";
          proxyWebsockets = true;
          extraConfig = config.homelab.privateClientsOnly;
        };
      };

      systemd.services.${name} = {
        environment.DOTNET_EnableDiagnostics = "0";
        serviceConfig = {
          StateDirectory = name;
          StateDirectoryMode = "0700";
        };
      };
    };
}
