{ self, inputs, ... }:
{
  flake.modules.nixos.homelab-openhome =
    { config, ... }:
    let
      cfg = config.services.openhome;
      domain = "openhome.${config.homelab.domain}";
      upstream = address: port: "http://${address}:${toString port}";
    in
    {
      imports = [ inputs.openhome.nixosModules.default ];

      sops.secrets.openhome_env.restartUnits = [
        "openhome-api.service"
        "openhome-mcp.service"
        "openhome-dashboard.service"
      ];

      services = {
        openhome = {
          environmentFile = config.sops.secrets.openhome_env.path;
          api.enable = true;
          mcp = {
            enable = true;
            allowedHosts = [ domain ];
          };
          dashboard.enable = true;
        };

        nginx.virtualHosts.${domain}.locations = {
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
      };
    };

  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    let
      host = inputs.nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          self.modules.nixos.homelab-openhome
          self.modules.nixos.homelab-proxy
          self.modules.nixos.openhome
          {
            programs.openhome = {
              enable = true;
              automations.enable = true;
            };
            networking.hostName = "pi";
            boot.isContainer = true;
            system.stateVersion = "26.05";
          }
        ];
      };
      inherit (host) config;
      unit = name: config.systemd.services."openhome-${name}";
      vhost = config.services.nginx.virtualHosts."openhome.pi.haahr.me";
      secret = config.sops.secrets.openhome_env;
      failedAssertions = map (failed: failed.message) (
        lib.filter (checked: !checked.assertion) config.assertions
      );
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        homelab-openhome-wiring = pkgs.runCommand "homelab-openhome-wiring" { } ''
          test '[]' = '${builtins.toJSON failedAssertions}'

          test '127.0.0.1:8000' = '${(unit "api").environment.API_BIND_ADDR}'
          test '127.0.0.1:8001' = '${(unit "mcp").environment.MCP_BIND_ADDR}'
          test '127.0.0.1:3000' = '${(unit "dashboard").environment.NITRO_HOST}:${(unit "dashboard").environment.NITRO_PORT}'
          test 'openhome.pi.haahr.me' = '${(unit "mcp").environment.MCP_ALLOWED_HOSTS}'

          test '/run/secrets/openhome_env' = '${builtins.head (unit "api").serviceConfig.EnvironmentFile}'
          test '/run/secrets/openhome_env' = '${builtins.head (unit "mcp").serviceConfig.EnvironmentFile}'
          test '/run/secrets/openhome_env' = '${builtins.head (unit "dashboard").serviceConfig.EnvironmentFile}'
          test '0:0400' = '${toString secret.uid}:${secret.mode}'
          test '["openhome-api.service","openhome-mcp.service","openhome-dashboard.service"]' = '${builtins.toJSON secret.restartUnits}'

          test 'pi.haahr.me' = '${vhost.useACMEHost}'
          test 'true' = '${builtins.toJSON vhost.forceSSL}'
          test 'http://127.0.0.1:8000' = '${vhost.locations."/api/".proxyPass}'
          test 'http://127.0.0.1:8001' = '${vhost.locations."/mcp".proxyPass}'
          test 'http://127.0.0.1:3000' = '${vhost.locations."/".proxyPass}'
          grep -F 'proxy_buffering off;' <<<'${vhost.locations."/mcp".extraConfig}'
          grep -F 'allow 100.64.0.0/10;' <<<'${vhost.locations."/".extraConfig}'
          grep -F 'deny all;' <<<'${vhost.locations."/".extraConfig}'
          test 0 = "$(grep -cF 'deny' <<<'${vhost.locations."/api/".extraConfig}${
            vhost.locations."/mcp".extraConfig
          }')"

          test 'openhome' = '${config.users.users.openhome.group}'
          test 'true' = '${builtins.toJSON (config.systemd.services ? "openhome-optical-at-shutdown")}'

          touch "$out"
        '';
      };
    };
}
