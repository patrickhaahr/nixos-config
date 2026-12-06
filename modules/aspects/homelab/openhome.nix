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
          sopsFile = lib.mkDefault sopsFile;
          restartUnits = [
            "openhome-api.service"
            "openhome-mcp.service"
            "openhome-dashboard.service"
          ];
        };
        openhome_backlight_profile = {
          sopsFile = lib.mkDefault sopsFile;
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
    {
      lib,
      pkgs,
      ...
    }:
    let
      config = self.nixosConfigurations.lili.config;
      unit = name: config.systemd.services."openhome-${name}";
      vhost = config.services.nginx.virtualHosts."openhome.haahr.me";
      hostVhost = config.services.nginx.virtualHosts."openhome.lili.haahr.me";
      cert = config.security.acme.certs."lili.haahr.me";
      secret = config.sops.secrets.openhome_env;
      backlightSecret = config.sops.secrets.openhome_backlight_profile;
      stateBind = config.fileSystems."/var/lib/openhome";
      firewall = config.networking.firewall;
      portsOpen =
        lib.any
          (
            port:
            lib.elem port firewall.allowedTCPPorts
            || lib.any (iface: lib.elem port iface.allowedTCPPorts) (lib.attrValues firewall.interfaces)
          )
          [
            8000
            8001
            3000
          ];
      failedAssertions = map (failed: failed.message) (
        lib.filter (checked: !checked.assertion) config.assertions
      );
      secretsRuleCheck = pkgs.writeText "openhome-secrets-rule.py" ''
        import re
        import sys

        import yaml

        text = open(sys.argv[1]).read()
        zaza = re.search(r"&zaza (age1\w+)", text).group(1)
        rule = next(
            r
            for r in yaml.safe_load(text)["creation_rules"]
            if re.search(r["path_regex"], "secrets/lili-openhome.yaml")
        )
        recipients = [key for group in rule["key_groups"] for key in group["age"]]
        actual = [entry["recipient"] for entry in yaml.safe_load(open(sys.argv[2]))["sops"]["age"]]
        assert zaza not in recipients, "the lili-openhome rule includes zaza"
        assert zaza not in actual, "secrets/lili-openhome.yaml is encrypted to zaza"
      '';
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        homelab-openhome-wiring =
          pkgs.runCommand "homelab-openhome-wiring"
            { nativeBuildInputs = [ (pkgs.python3.withPackages (ps: [ ps.pyyaml ])) ]; }
            ''
              test '[]' = '${builtins.toJSON failedAssertions}'

              test '127.0.0.1:8000' = '${(unit "api").environment.API_BIND_ADDR}'
              test '127.0.0.1:8001' = '${(unit "mcp").environment.MCP_BIND_ADDR}'
              test '127.0.0.1:3000' = '${(unit "dashboard").environment.NITRO_HOST}:${(unit "dashboard").environment.NITRO_PORT}'
              test 'openhome.lili.haahr.me,openhome.haahr.me' = '${(unit "mcp").environment.MCP_ALLOWED_HOSTS}'
              test 'false' = '${(unit "api").environment.DOCKER_ENABLED}'
              test 'false' = '${builtins.toJSON portsOpen}'

              test 'true' = '${builtins.toJSON config.hardware.bluetooth.enable}'
              test 'true' = '${builtins.toJSON (lib.elem "bluetooth.service" (unit "api").after)}'
              test 'unix:path=/run/dbus/system_bus_socket' = '${(unit "api").environment.DBUS_SYSTEM_BUS_ADDRESS}'
              test '/run/secrets/openhome_backlight_profile' = '${(unit "api").environment.BACKLIGHT_PROFILE_BACKUP}'
              test 'openhome:0400' = '${backlightSecret.owner}:${backlightSecret.mode}'

              test 'false' = '${(unit "api").environment.ADGUARD_INSECURE_TLS}'
              test 'false' = '${(unit "api").environment.MAP_DEMO_ORIGIN}'
              test 'https://ors.zaza.haahr.me/ors' = '${(unit "api").environment.OPENROUTESERVICE_URL}'
              test 'https://immich.haahr.me' = '${(unit "api").environment.IMMICH_URL}'
              test 'https://web1250.azurewebsites.net' = '${(unit "api").environment.MOVIA_API_URL}'

              test '/run/secrets/openhome_env' = '${builtins.head (unit "api").serviceConfig.EnvironmentFile}'
              test '/run/secrets/openhome_env' = '${builtins.head (unit "mcp").serviceConfig.EnvironmentFile}'
              test '/run/secrets/openhome_env' = '${builtins.head (unit "dashboard").serviceConfig.EnvironmentFile}'
              test '0:0400' = '${toString secret.uid}:${secret.mode}'
              test '["openhome-api.service","openhome-mcp.service","openhome-dashboard.service"]' = '${builtins.toJSON secret.restartUnits}'
              python3 -I ${secretsRuleCheck} ${../../../.sops.yaml} ${../../../secrets/lili-openhome.yaml}

              test 'lili.haahr.me' = '${vhost.useACMEHost}'
              test 'true' = '${builtins.toJSON vhost.forceSSL}'
              test 'lili.haahr.me' = '${hostVhost.useACMEHost}'
              test 'true' = '${builtins.toJSON hostVhost.forceSSL}'
              test 'true' = '${builtins.toJSON (lib.elem "openhome.haahr.me" cert.extraDomainNames)}'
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
              test '906:906' = '${toString config.users.users.openhome.uid}:${toString config.users.groups.openhome.gid}'
              test '/mnt/hdd/state/openhome' = '${stateBind.device}'
              test 'true' = '${builtins.toJSON (lib.elem "/mnt/hdd" stateBind.depends)}'
              test 'true' = '${builtins.toJSON (lib.elem "/var/lib/openhome" (unit "api").unitConfig.RequiresMountsFor)}'
              test 'true' = '${builtins.toJSON (lib.elem "/var/lib/openhome/.migrated" (unit "api").unitConfig.ConditionPathExists)}'
              test 'true' = '${builtins.toJSON (lib.elem "/var/lib/openhome" (unit "mcp").unitConfig.RequiresMountsFor)}'
              test 'true' = '${builtins.toJSON (lib.elem "/var/lib/openhome" (unit "dashboard").unitConfig.RequiresMountsFor)}'

              touch "$out"
            '';
      };
    };
}
