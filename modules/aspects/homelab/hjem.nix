{ self, inputs, ... }:
{
  flake.modules.nixos.homelab-hjem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      package = inputs.hjem.packages.x86_64-linux.hjem-arm64;
      domain = "hjem.haahr.me";
      state = "/var/lib/hjem";
      secrets = "/var/lib/hjem-secrets";
      powerKeys = [
        "lili"
        "nika"
        "vivi"
        "zaza"
        "known_hosts"
      ];
      shared = config.services.openhome.api.settings;
      api = "127.0.0.1:8300";
      mcp = "127.0.0.1:8301";
      dashboard = "127.0.0.1:8302";
      server =
        name: settings:
        let
          isApi = name == "api";
          dependencies = [ "hjem-secrets.service" ] ++ lib.optional (!isApi) "hjem-api.service";
        in
        {
          path = lib.optionals isApi [
            pkgs.openssh
            pkgs.coreutils
          ];
          wantedBy = [ "multi-user.target" ];
          after = dependencies;
          requires = [ "hjem-secrets.service" ];
          wants = lib.optional (!isApi) "hjem-api.service";
          environment = settings // lib.optionalAttrs (!isApi) { HJEM_API_URL = "http://${api}"; };
          serviceConfig = {
            ExecStart = "${package}/bin/hjem-${name}";
            EnvironmentFile = [
              "${secrets}/api.env"
            ]
            ++ lib.optionals isApi [
              "${secrets}/push.env"
              "/run/hjem-integrations/providers.env"
              config.sops.secrets.openhome_lichess.path
            ];
            LoadCredential = lib.optionals isApi (
              map (key: "${key}:${config.sops.secrets."openhome_power_${key}".path}") powerKeys
            );
            User = "hjem";
            Group = "hjem";
            UMask = "0077";
            Restart = "on-failure";
            RestartSec = 5;
            NoNewPrivileges = true;
            ProtectHome = true;
            ProtectSystem = "strict";
            PrivateTmp = true;
            PrivateDevices = true;
            ReadWritePaths = lib.optional isApi state;
            InaccessiblePaths = [
              "/var/lib/openhome"
              "/var/lib/openhome-integrations"
              "/mnt/hdd"
            ];
          };
        };
      proxy = address: {
        proxyPass = "http://${address}";
        extraConfig = config.homelab.privateClientsOnly;
      };
    in
    {
      imports = [ self.modules.nixos.homelab-backup-client ];
      users = {
        users.hjem = {
          isSystemUser = true;
          uid = 908;
          group = "hjem";
        };
        groups.hjem.gid = 908;
      };
      homelab.backup = {
        paths = [ state ];
        sqlite = lib.listToAttrs (
          map
            (db: {
              name = "hjem-${db}";
              value = {
                path = "${state}/${db}.db";
                user = "hjem";
              };
            })
            [
              "app"
              "food"
              "noop"
            ]
        );
      };
      sops.secrets =
        lib.genAttrs
          (
            [
              "openhome_env"
              "openhome_power_env"
              "openhome_lichess"
            ]
            ++ map (key: "openhome_power_${key}") powerKeys
          )
          (_: {
            restartUnits = [
              "hjem-secrets.service"
              "hjem-api.service"
            ];
          });
      systemd.services = {
        hjem-secrets = {
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            WorkingDirectory = secrets;
            RuntimeDirectory = "hjem-integrations";
            RuntimeDirectoryMode = "0700";
            UMask = "0077";
          };
          script = ''
            if test -f .initialize; then
              for pair in api:API_KEY push:NOOP_PUSH_TOKEN; do
                file="''${pair%:*}.env"
                if ! test -e "$file"; then
                  key=$(${lib.getExe pkgs.openssl} rand -hex 32)
                  printf '%s=%s\n' "''${pair#*:}" "$key" > "$file.tmp"
                  mv "$file.tmp" "$file"
                fi
              done
              rm .initialize
            fi
            test -s api.env
            test -s push.env
            ${pkgs.gnugrep}/bin/grep -E '^(IR_BASE_URL|SWITCHBOT_BASE_URL|ADGUARD_HOST|ADGUARD_USERNAME|ADGUARD_PASSWORD|WEATHER_LATITUDE|WEATHER_LONGITUDE|MAP_ORIGIN_LATITUDE|MAP_ORIGIN_LONGITUDE|IMMICH_API_KEY|IMMICH_ALBUM_IDS|TMDB_READ_ACCESS_TOKEN|MOVIA_STOP_ID)=' ${config.sops.secrets.openhome_env.path} > "$RUNTIME_DIRECTORY/providers.env"
            ${pkgs.gnused}/bin/sed -n '/^OPENHOME_/ { s/^OPENHOME_/HJEM_/; s|/run/credentials/openhome-api.service/|/run/credentials/hjem-api.service/|g; p; }' ${config.sops.secrets.openhome_power_env.path} >> "$RUNTIME_DIRECTORY/providers.env"
          '';
        };
        hjem-api = server "api" {
          inherit (shared) IMMICH_URL MOVIA_API_URL OPENROUTESERVICE_URL;
          inherit (config.systemd.services.openhome-api.environment) LICHESS_RATED NOOP_STEPS_PER_MOTION;
          API_BIND_ADDR = api;
          DATABASE_URL = "sqlite:${state}/app.db";
          NOOP_DB_URL = "sqlite:${state}/noop.db";
          FOOD_DB_URL = "sqlite:${state}/food.db";
        };
        hjem-mcp = server "mcp" {
          MCP_BIND_ADDR = mcp;
          MCP_ALLOWED_HOSTS = domain;
        };
        hjem-dashboard = server "dashboard" {
          DASHBOARD_BIND_ADDR = dashboard;
          DASHBOARD_ORIGIN = "https://${domain}";
          DASHBOARD_ASSETS = "${package}/share/hjem/assets";
        };
      };
      services.nginx = {
        appendHttpConfig = ''
          map $http_authorization $hjem_api_backend {
            "" ${dashboard};
            default ${api};
          }
        '';
        virtualHosts.${domain}.locations = {
          "/api/" = proxy "$hjem_api_backend";
          "/mcp" = proxy mcp // {
            extraConfig = config.homelab.privateClientsOnly + "proxy_buffering off;";
          };
          "/" = proxy dashboard;
        };
      };
    };
}
