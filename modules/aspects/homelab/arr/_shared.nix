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

  credential = id: { "$credential" = id; };

  credentialIds =
    lib: desired:
    lib.unique (
      map (placeholder: placeholder."$credential") (lib.collect (value: value ? "$credential") desired)
    );

  jellyfinHost = "jellyfin.haahr.me";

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

  provisionerUnit =
    { config, lib }:
    {
      description,
      bound,
      command,
      credentials,
    }:
    {
      inherit description;
      wantedBy = bound;
      bindsTo = bound;
      after = bound;
      startLimitIntervalSec = 600;
      startLimitBurst = 8;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecCondition = map (unit: "${config.systemd.package}/bin/systemctl -q is-active ${unit}") bound;
        ExecStart = command;
        Restart = "on-failure";
        RestartSec = "30s";
        TimeoutStartSec = "10min";
        LoadCredential = map (id: "${id}:${config.sops.secrets.${id}.path}") credentials;
        DynamicUser = true;
        UMask = "0077";
        IPAddressDeny = "any";
        IPAddressAllow = "localhost";
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        CapabilityBoundingSet = "";
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateUsers = true;
        ProtectHome = true;
        ProtectClock = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectControlGroups = true;
        ProtectProc = "invisible";
        ProcSubset = "pid";
        RestrictNamespaces = true;
        RestrictRealtime = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
          "~@resources"
        ];
      };
    };

  languages = {
    original = -2;
    any = -1;
    english = 1;
  };

  servarr =
    {
      name,
      database,
      api,
      library ? null,
    }:
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.${name};
      secret = "${name}_env";
      vhost = "${name}.${config.homelab.domain}";
      tree = config.homelab.mediaTree;
      writesMedia = library != null;
      json = pkgs.formats.json { };
      url = "http://127.0.0.1:${toString cfg.settings.server.port}/api/${api}";
      apiKey = credential secret // {
        env = "${lib.toUpper name}__AUTH__APIKEY";
      };
      arrSecret.sopsFile = ../../../../secrets/${config.networking.hostName}-arr.yaml;
      qbittorrent = config.services.qbittorrent;
      downloads = writesMedia && qbittorrent.enable;
      provisioner = "${name}-provision";
      desired = config.homelab.arr.provision.${name};
      credentials = credentialIds lib desired;
      bound = [ "${name}.service" ] ++ lib.optional downloads "qbittorrent.service";
    in
    {
      imports =
        with self.modules.nixos;
        [
          homelab-backup-client
          sops
        ]
        ++ lib.optional writesMedia (mediaWriter name);

      options.homelab.arr.provision.${name} = lib.mkOption {
        inherit (json) type;
        description = "What ${provisioner} converges ${name} onto at every start: the API, the login, root folders, and providers by kind and name, with `{ \"$credential\" = <sops secret>; }` standing for secrets.";
      };

      config = {
        homelab = {
          arr.provision.${name} = lib.mkMerge [
            {
              inherit url apiKey;
              waitFor.${url} = apiKey;
              host = {
                username = credential "arr_username";
                password = credential "arr_password";
                passwordConfirmation = credential "arr_password";
              };
            }
            (lib.mkIf writesMedia {
              rootFolders = [ "${tree}/${library.folder}" ];
              customFormats."Not English or Original".specifications =
                lib.mapAttrsToList
                  (name: language: {
                    inherit name;
                    implementation = "LanguageSpecification";
                    negate = true;
                    required = true;
                    fields.value = language;
                  })
                  {
                    "Not English" = languages.english;
                    "Not Original" = languages.original;
                  };
              qualityProfiles = {
                minFormatScore = 0;
                formatScores."Not English or Original" = -10000;
              };
              providers.notification.Jellyfin = lib.genAttrs library.triggers (_: true) // {
                implementation = "MediaBrowser";
                fields = {
                  host = jellyfinHost;
                  port = 443;
                  useSsl = true;
                  apiKey = credential "jellyfin_api_key";
                  updateLibrary = true;
                  mapFrom = "${tree}/${library.folder}";
                  mapTo = "/${library.folder}";
                };
              };
            })
            (lib.mkIf downloads {
              providers.downloadclient.qBittorrent = {
                implementation = "QBittorrent";
                enable = true;
                fields = {
                  host = "127.0.0.1";
                  port = qbittorrent.webuiPort;
                  username = credential "qbittorrent_webui_username";
                  password = credential "qbittorrent_webui_password";
                  ${library.categoryField} = library.category;
                };
              };
            })
          ];

          backup = {
            paths = [ "/var/lib/${name}" ];
            exclude = logExcludes cfg.dataDir;
            sqlite.${name} = {
              path = "${cfg.dataDir}/${database}";
              user = config.systemd.services.${name}.serviceConfig.User;
            };
          };
        };

        sops.secrets = lib.mkMerge [
          {
            ${secret} = arrSecret // {
              restartUnits = [ "${name}.service" ];
            };
            arr_username = arrSecret;
            arr_password = arrSecret;
          }
          (lib.mkIf writesMedia { jellyfin_api_key = arrSecret; })
          (lib.genAttrs credentials (_: {
            restartUnits = [ "${provisioner}.service" ];
          }))
        ];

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

          nginx.virtualHosts.${vhost}.locations."/" = {
            proxyPass = "http://127.0.0.1:${toString cfg.settings.server.port}";
            proxyWebsockets = true;
            extraConfig = config.homelab.privateClientsOnly;
          };
        };

        systemd.services = {
          ${name} = {
            environment.DOTNET_EnableDiagnostics = "0";
            serviceConfig = {
              StateDirectory = name;
              StateDirectoryMode = "0700";
            };
          };

          ${provisioner} = provisionerUnit { inherit config lib; } {
            description = "Converge ${name} onto the objects Nix declares for it";
            inherit bound credentials;
            command = "${lib.getExe pkgs.python3} -I -B ${./provision.py} ${json.generate "${provisioner}.json" desired}";
          };
        };
      };
    };
}
