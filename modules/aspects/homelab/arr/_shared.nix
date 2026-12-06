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

  servarr =
    {
      name,
      database,
      writesMedia,
    }:
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.services.${name};
      secret = "${name}_env";
      vhost = "${name}.${config.homelab.domain}";
      tree = config.homelab.mediaTree;
    in
    {
      imports =
        with self.modules.nixos;
        [
          homelab-backup-client
          sops
        ]
        ++ lib.optional writesMedia homelab-media-host;

      sops.secrets.${secret} = {
        sopsFile = ../../../../secrets/${config.networking.hostName}-arr.yaml;
        restartUnits = [ "${name}.service" ];
      };

      services.${name} = {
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

      systemd.services.${name} = lib.mkMerge [
        {
          environment.DOTNET_EnableDiagnostics = "0";
          serviceConfig = {
            StateDirectory = name;
            StateDirectoryMode = "0700";
          };
        }
        (lib.mkIf writesMedia {
          requires = [ "media-tree.service" ];
          after = [ "media-tree.service" ];
          unitConfig.RequiresMountsFor = [ tree ];
          serviceConfig.UMask = lib.mkForce "0002";
        })
      ];

      homelab.backup = {
        paths = [ "/var/lib/${name}" ];
        exclude = logExcludes cfg.dataDir;
        sqlite.${name} = {
          path = "${cfg.dataDir}/${database}";
          user = config.systemd.services.${name}.serviceConfig.User;
        };
      };

      services.nginx.virtualHosts.${vhost}.locations."/" = {
        proxyPass = "http://127.0.0.1:${toString cfg.settings.server.port}";
        proxyWebsockets = true;
        extraConfig = config.homelab.privateClientsOnly;
      };
    };
}
