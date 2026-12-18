{ self, inputs, ... }:
{
  flake.modules.nixos.homelab-openhome =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.openhome;
      nika = inputs.nixpkgs.legacyPackages.x86_64-linux;
      cross = nika.pkgsCross.aarch64-multiplatform;
      bun = inputs.openhome.inputs.nixpkgs.legacyPackages.aarch64-linux.bun;
      dashboard = inputs.openhome.packages.x86_64-linux.openhome-dashboard;
      dashboardDomain = "openhome.haahr.me";
      domains = [
        "openhome.${config.homelab.domain}"
        dashboardDomain
      ];
      zazaDomain = self.nixosConfigurations.zaza.config.homelab.domain;
      sopsFile = ../../../secrets/${config.networking.hostName}-openhome.yaml;
      apiSecret = {
        inherit sopsFile;
        restartUnits = [ "openhome-api.service" ];
      };
      upstream = address: port: "http://${address}:${toString port}";
      stateDir = "/var/lib/openhome";
      integrationDir = "/var/lib/openhome-integrations";
      credentials = "/run/credentials/openhome-api.service";
      locations = {
        "/api/".proxyPass = upstream cfg.api.listenAddress cfg.api.port;
        "/mcp" = {
          proxyPass = upstream cfg.mcp.listenAddress cfg.mcp.port;
          extraConfig = "proxy_buffering off;";
        };
        "^~ /settings/integrations" = {
          proxyPass = upstream cfg.dashboard.host cfg.dashboard.port;
          extraConfig = ''
            ${config.homelab.privateClientsOnly}
            access_log off;
            error_log /dev/null;
          '';
        };
        "/" = {
          proxyPass = upstream cfg.dashboard.host cfg.dashboard.port;
          extraConfig = config.homelab.privateClientsOnly;
        };
      };
    in
    {
      imports = [
        inputs.openhome.nixosModules.default
        self.modules.nixos.sops
        self.modules.nixos.homelab-backup-client
      ];

      homelab.backup = {
        paths = [ stateDir ];
        sqlite = lib.listToAttrs (
          map
            (db: {
              name = "openhome-${db}";
              value = {
                path = "${stateDir}/${db}.db";
                user = "openhome";
              };
            })
            [
              "app"
              "food"
              "noop"
            ]
        );
      };

      users = {
        users.openhome.uid = 906;
        groups.openhome.gid = 906;
      };

      systemd.services = {
        openhome-dashboard.environment.DASHBOARD_ORIGIN = "https://${dashboardDomain}";
        openhome-api = {
          path = [ pkgs.openssh ];
          environment = {
            INTEGRATIONS_MEMBERS_FILE = "${credentials}/members.json";
            INTEGRATIONS_KEY_FILE = "${credentials}/key.json";
            LICHESS_RATED = "true";
            NOOP_STEPS_PER_MOTION = "1.421298628376548";
          };
          serviceConfig = {
            LoadCredential =
              map (name: "${name}:${config.sops.secrets."openhome_power_${name}".path}") [
                "lili"
                "nika"
                "vivi"
                "zaza"
                "known_hosts"
              ]
              ++ [
                "members.json:${integrationDir}/members.json"
                "key.json:${integrationDir}/key.json"
              ];
            EnvironmentFile = lib.mkAfter [
              config.sops.secrets.openhome_lichess.path
              config.sops.secrets.openhome_power_env.path
            ];
          };
        };
      };

      sops.secrets = {
        openhome_lichess = apiSecret;
        openhome_power_env = apiSecret;
        openhome_power_lili = apiSecret;
        openhome_power_nika = apiSecret;
        openhome_power_vivi = apiSecret;
        openhome_power_zaza = apiSecret;
        openhome_power_known_hosts = apiSecret;
        openhome_env = {
          inherit sopsFile;
          restartUnits = [
            "openhome-api.service"
            "openhome-mcp.service"
            "openhome-dashboard.service"
          ];
        };
        openhome_backlight_profile = {
          inherit sopsFile;
          owner = "openhome";
          mode = "0400";
          restartUnits = [ "openhome-api.service" ];
        };
      };

      services = {
        openhome = {
          environmentFile = config.sops.secrets.openhome_env.path;
          api = {
            package =
              let
                api = cross.callPackage (inputs.openhome.outPath + "/nix/packages/api.nix") { };
              in
              api.overrideAttrs (old: {
                env = old.env // {
                  HOST_PKG_CONFIG_PATH = "${nika.sqlite.dev}/lib/pkgconfig";
                };
              });
            enable = true;
            backlight = {
              enable = true;
              profileBackup = config.sops.secrets.openhome_backlight_profile.path;
            };
            settings = {
              ADGUARD_INSECURE_TLS = false;
              MAP_DEMO_ORIGIN = false;
              OPENROUTESERVICE_URL = "https://ors.${zazaDomain}/ors";
              IMMICH_URL = "https://immich.haahr.me";
              MOVIA_API_URL = "https://web1250.azurewebsites.net";
            };
          };
          mcp = {
            enable = true;
            package = cross.callPackage (inputs.openhome.outPath + "/nix/packages/mcp.nix") { };
            allowedHosts = domains;
          };
          dashboard = {
            package =
              cross.runCommand "openhome-dashboard-${dashboard.version}"
                {
                  nativeBuildInputs = [ cross.buildPackages.makeBinaryWrapper ];
                  meta.mainProgram = "openhome-dashboard";
                  passthru.bundle = dashboard;
                  disallowedReferences = [
                    dashboard
                    nika.bun
                  ];
                }
                ''
                  mkdir -p $out/bin
                  cp -r ${dashboard}/share $out/
                  makeBinaryWrapper ${lib.getExe bun} $out/bin/openhome-dashboard \
                    --add-flags $out/share/openhome-dashboard/server/index.mjs \
                    --set-default NODE_ENV production
                '';
            enable = true;
          };
        };

        nginx.virtualHosts = lib.genAttrs domains (domain: {
          locations =
            locations
            // lib.optionalAttrs (domain != dashboardDomain) {
              "^~ /settings/integrations".extraConfig = ''
                access_log off;
                error_log /dev/null;
                if ($request_method !~ ^(GET|HEAD)$) { return 403; }
                return 302 https://${dashboardDomain}$request_uri;
              '';
              "/" = locations."/" // {
                extraConfig = ''
                  ${config.homelab.privateClientsOnly}
                  if ($http_sec_fetch_dest = document) { return 302 https://${dashboardDomain}$request_uri; }
                '';
              };
            };
        });
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      config = self.nixosConfigurations.lili.config;
      cfg = config.services.openhome;
      env = name: config.systemd.services."openhome-${name}".environment;
      locations = config.services.nginx.virtualHosts."openhome.haahr.me".locations;
      firewall = config.networking.firewall;
      openPorts =
        firewall.allowedTCPPorts
        ++ lib.concatMap (i: i.allowedTCPPorts) (lib.attrValues firewall.interfaces);
      failures =
        lib.concatMap
          (
            name:
            let
              package = cfg.${name}.package;
            in
            lib.optional (
              package.system != "x86_64-linux" || package.stdenv.hostPlatform.system != "aarch64-linux"
            ) "Lili’s OpenHome ${name} must build on x86_64-linux for aarch64-linux"
          )
          [
            "api"
            "mcp"
            "dashboard"
          ]
        ++ lib.optional (
          (cfg.dashboard.package.bundle.system or null) != "x86_64-linux"
        ) "Lili’s dashboard assets must build on x86_64-linux"
        ++ lib.optional (
          !lib.hasPrefix "127.0.0.1:" (env "api").API_BIND_ADDR
          || !lib.hasPrefix "127.0.0.1:" (env "mcp").MCP_BIND_ADDR
          || (env "dashboard").NITRO_HOST != "127.0.0.1"
        ) "an OpenHome service does not bind loopback"
        ++ lib.optional (lib.any (port: lib.elem port openPorts) [
          cfg.api.port
          cfg.mcp.port
          cfg.dashboard.port
        ]) "an OpenHome port is open in the firewall"
        ++ lib.optional (
          !lib.elem "openhome.haahr.me" config.security.acme.certs.${config.homelab.domain}.extraDomainNames
        ) "openhome.haahr.me is not in lili's certificate"
        ++ lib.optional (
          locations."/".extraConfig != config.homelab.privateClientsOnly
        ) "the dashboard admits more than private clients"
        ++ lib.optional (
          (env "dashboard").DASHBOARD_ORIGIN != "https://openhome.haahr.me"
          || (env "api").INTEGRATIONS_MEMBERS_FILE != "/run/credentials/openhome-api.service/members.json"
          || (env "api").INTEGRATIONS_KEY_FILE != "/run/credentials/openhome-api.service/key.json"
        ) "OpenHome integrations must use the canonical dashboard origin and API credentials"
        ++ lib.optional (lib.any (path: lib.hasInfix "deny" locations.${path}.extraConfig) [
          "/api/"
          "/mcp"
        ]) "the API or MCP endpoint is not open";
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        homelab-openhome-wiring =
          if failures == [ ] then
            pkgs.runCommand "homelab-openhome-wiring" { } "touch $out"
          else
            throw "homelab-openhome-wiring failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
