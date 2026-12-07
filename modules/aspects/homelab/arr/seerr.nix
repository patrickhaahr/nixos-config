{ self, ... }:
let
  shared = import ./_shared.nix { inherit self; };
  uid = 905;
  qualityProfile = "HD-1080p";
  servers = {
    sonarr = {
      seriesType = "standard";
      animeSeriesType = "anime";
      enableSeasonFolders = true;
    };
    radarr.minimumAvailability = "released";
  };
in
{
  flake.modules.nixos.homelab-seerr =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.seerr;
      json = pkgs.formats.json { };
      vhost = "seerr.${config.homelab.domain}";
      origin = "http://127.0.0.1:${toString cfg.port}";
      arrSecret.sopsFile = ../../../../secrets/${config.networking.hostName}-arr.yaml;
      apps = lib.intersectAttrs servers (config.homelab.arr.provision or { });
      units = map (app: "${app}.service") (lib.attrNames apps);
      scripts = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [
          ./provision.py
          ./seerr_provision.py
        ];
      };
      desired = {
        url = "${origin}/api/v1";
        apiKey = shared.credential "seerr_api_key";
        network.trustProxy = true;
        servers = lib.mapAttrs (app: declared: {
          inherit (declared) url apiKey;
          inherit qualityProfile;
          server = servers.${app} // {
            name = lib.toSentenceCase app;
            hostname = "127.0.0.1";
            port = config.services.${app}.settings.server.port;
            inherit (declared) apiKey;
            useSsl = false;
            baseUrl = "";
            activeDirectory = lib.head declared.rootFolders;
            is4k = false;
            isDefault = true;
            syncEnabled = true;
          };
        }) apps;
      };
      credentials = shared.credentialIds lib desired;
    in
    {
      imports = with self.modules.nixos; [
        homelab-backup-client
        sops
      ];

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

      sops = {
        secrets = lib.mkMerge [
          { seerr_api_key = arrSecret; }
          (lib.genAttrs credentials (_: {
            restartUnits = [ "seerr-provision.service" ];
          }))
        ];
        templates."seerr.env" = {
          content = ''
            API_KEY=${config.sops.placeholder.seerr_api_key}
          '';
          restartUnits = [ "seerr.service" ];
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

        nginx.virtualHosts.${vhost}.locations."/" = {
          proxyPass = origin;
          proxyWebsockets = true;
          extraConfig = config.homelab.privateClientsOnly;
        };
      };

      systemd.services = {
        seerr = {
          environment.HOST = "127.0.0.1";
          serviceConfig = {
            DynamicUser = lib.mkForce false;
            User = "seerr";
            Group = "seerr";
            StateDirectoryMode = "0700";
            UMask = "0077";
            EnvironmentFile = config.sops.templates."seerr.env".path;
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

        seerr-provision = lib.mkMerge [
          (shared.provisionerUnit { inherit config lib; } {
            description = "Converge Seerr onto the Sonarr and Radarr servers Nix declares";
            bound = [ "seerr.service" ];
            inherit credentials;
            command = "${lib.getExe pkgs.python3} -B -E -s ${scripts}/seerr_provision.py ${json.generate "seerr-provision.json" desired}";
          })
          {
            wants = units;
            after = units;
          }
        ];
      };
    };
}
