{ self, inputs, ... }:
{
  flake.modules.nixos.homelab-openhome =
    { config, lib, ... }:
    let
      cfg = config.services.openhome;
      domains = [
        "openhome.${config.homelab.domain}"
        "openhome.haahr.me"
      ];
      zazaDomain = self.nixosConfigurations.zaza.config.homelab.domain;
      sopsFile = ../../../secrets/${config.networking.hostName}-openhome.yaml;
      upstream = address: port: "http://${address}:${toString port}";
      stateDir = "/var/lib/openhome";
      locations = {
        "/api/".proxyPass = upstream cfg.api.listenAddress cfg.api.port;
        "/mcp" = {
          proxyPass = upstream cfg.mcp.listenAddress cfg.mcp.port;
          extraConfig = "proxy_buffering off;";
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

      sops.secrets = {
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
            allowedHosts = domains;
          };
          dashboard.enable = true;
        };

        nginx.virtualHosts = lib.genAttrs domains (_: {
          inherit locations;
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
        lib.optional (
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
