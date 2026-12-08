{ self }:
{
  apps = [
    "sonarr"
    "radarr"
    "prowlarr"
  ];

  hardening = {
    CapabilityBoundingSet = "";
    NoNewPrivileges = true;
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

  servarr =
    {
      name,
      writesMedia ? false,
    }:
    { config, lib, ... }:
    let
      cfg = config.services.${name};
      secret = "${name}_env";
      logExcludes = [
        "${cfg.dataDir}/logs"
        "${cfg.dataDir}/logs.db*"
        "${cfg.dataDir}/Backups"
        "${cfg.dataDir}/MediaCover"
      ];
    in
    {
      imports =
        with self.modules.nixos;
        [
          homelab-backup-client
          sops
        ]
        ++ lib.optional writesMedia homelab-media-host;

      homelab = {
        backup = {
          paths = [ "/var/lib/${name}" ];
          exclude = logExcludes;
          sqlite.${name} = {
            path = "${cfg.dataDir}/${name}.db";
            user = config.systemd.services.${name}.serviceConfig.User;
          };
        };
      }
      // lib.optionalAttrs writesMedia { mediaWriters = [ name ]; };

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
