{ self, ... }:
let
  shared = import ./_shared.nix { inherit self; };
  inherit (shared) credential;
  uid = 904;
in
{
  flake.modules.nixos.homelab-bazarr =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.bazarr;
      json = pkgs.formats.json { };
      vhost = "bazarr.${config.homelab.domain}";
      origin = "http://127.0.0.1:${toString cfg.listenPort}";
      arrSecret.sopsFile = ../../../../secrets/${config.networking.hostName}-arr.yaml;
      apiKey = credential "bazarr_api_key";
      connection = app: {
        ip = "127.0.0.1";
        port = config.services.${app}.settings.server.port;
        apikey = credential "${app}_env" // {
          env = "${lib.toUpper app}__AUTH__APIKEY";
        };
      };
      scripts = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [
          ./provision.py
          ./prepare_bazarr.py
          ./bazarr_provision.py
        ];
      };
      desired = {
        url = "${origin}/api";
        inherit apiKey;
        profile = {
          name = "English and Danish";
          languages = [
            "en"
            "da"
          ];
        };
      };
      credentials = shared.credentialIds lib config.homelab.bazarr.settings;
    in
    {
      imports = with self.modules.nixos; [
        homelab-backup-client
        sops
        (shared.mediaWriter "bazarr")
      ];

      options.homelab.bazarr.settings = lib.mkOption {
        inherit (json) type;
        description = "Keys merged into Bazarr's config.yaml at every start, every other key left as Bazarr or its UI wrote it, with `{ \"$credential\" = <sops secret>; }` standing for secrets.";
      };

      config = {
        homelab = {
          bazarr.settings = {
            general = {
              ip = "127.0.0.1";
              port = cfg.listenPort;
              use_sonarr = true;
              use_radarr = true;
              use_jellyfin = true;
              use_embedded_subs = true;
              serie_default_enabled = true;
              movie_default_enabled = true;
              enabled_providers = [
                "opensubtitlescom"
                "gestdown"
                "yifysubtitles"
                "tvsubtitles"
              ];
            };
            auth = {
              type = "form";
              username = credential "arr_username";
              password = credential "arr_password" // {
                digest = "md5";
              };
              apikey = apiKey;
            };
            sonarr = connection "sonarr";
            radarr = connection "radarr";
            opensubtitlescom = {
              username = credential "opensubtitles_username";
              password = credential "opensubtitles_password";
            };
            jellyfin = {
              url = "https://${shared.jellyfinHost}";
              apikey = credential "jellyfin_api_key";
              update_series_library = true;
              update_movie_library = true;
            };
          };

          backup = {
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
        };

        sops.secrets = lib.genAttrs credentials (
          _:
          arrSecret
          // {
            restartUnits = [ "bazarr.service" ];
          }
        );

        users.users.bazarr.uid = uid;

        services = {
          bazarr = {
            enable = true;
            group = "media";
            package = pkgs.bazarr.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./bazarr-jellyfin-media-folders.patch ];
            });
          };

          nginx.virtualHosts.${vhost}.locations."/" = {
            proxyPass = origin;
            proxyWebsockets = true;
            extraConfig = config.homelab.privateClientsOnly;
          };
        };

        systemd.services = {
          bazarr.serviceConfig = {
            ExecStartPre = "${
              lib.getExe (pkgs.python3.withPackages (ps: [ ps.pyyaml ]))
            } -B -E -s ${scripts}/prepare_bazarr.py ${cfg.dataDir}/config/config.yaml ${json.generate "bazarr-settings.json" config.homelab.bazarr.settings}";
            LoadCredential = map (id: "${id}:${config.sops.secrets.${id}.path}") credentials;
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

          bazarr-provision = shared.provisionerUnit { inherit config lib; } {
            description = "Converge Bazarr onto the languages, profile and Jellyfin libraries Nix declares";
            bound = [ "bazarr.service" ];
            credentials = shared.credentialIds lib desired;
            command = "${lib.getExe pkgs.python3} -B -E -s ${scripts}/bazarr_provision.py ${json.generate "bazarr-provision.json" desired}";
          };
        };
      };
    };
}
