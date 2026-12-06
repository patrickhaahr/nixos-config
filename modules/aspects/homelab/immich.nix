{ self, ... }:
{
  flake.modules.nixos.homelab-immich =
    { config, lib, ... }:
    let
      cfg = config.services.immich;
      domains = [
        "immich.${config.homelab.domain}"
        "immich.haahr.me"
      ];
      upstream = "http://${cfg.host}:${toString cfg.port}";
    in
    {
      users = {
        users = {
          immich.uid = 901;
          redis-immich.uid = 907;
        };
        groups = {
          immich.gid = 901;
          redis-immich.gid = 907;
        };
      };

      services = {
        immich = {
          enable = true;
          host = "127.0.0.1";
          settings = {
            server.externalDomain = "https://immich.haahr.me";
            storageTemplate.enabled = true;
          };
        };

        postgresqlBackup = {
          enable = true;
          databases = [ cfg.database.name ];
          compression = "zstd";
        };

        nginx.virtualHosts = lib.genAttrs domains (_: {
          locations."/" = {
            proxyPass = upstream;
            proxyWebsockets = true;
            extraConfig = ''
              client_max_body_size 50000M;
              proxy_request_buffering off;
              proxy_read_timeout 600s;
              proxy_send_timeout 600s;
              send_timeout 600s;
            '';
          };
        });
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      config = self.nixosConfigurations.lili.config;
      inherit (config.dataDisks.partitions.hdd) mountPoint;
      cert = config.security.acme.certs.${config.homelab.domain};
      units = config.systemd.services;
      backupUnit = "postgresqlBackup-${config.services.immich.database.name}";
      onHdd =
        path:
        let
          bind = config.fileSystems.${path} or null;
        in
        bind != null && lib.elem mountPoint bind.depends;
      requiresHdd =
        unit: path: lib.elem path (lib.toList (units.${unit}.unitConfig.RequiresMountsFor or [ ]));
      failures = lib.filter (failure: failure != "") [
        (lib.optionalString (
          !lib.elem "immich.haahr.me" cert.extraDomainNames
        ) "immich.haahr.me is not in lili's certificate")
        (lib.optionalString (
          !(onHdd config.services.immich.mediaLocation)
          || !requiresHdd "immich-server" config.services.immich.mediaLocation
        ) "Immich's mediaLocation is not on the HDD, or immich-server does not require it")
        (lib.optionalString (
          !(onHdd "/var/lib/postgresql") || !requiresHdd "postgresql" "/var/lib/postgresql"
        ) "PostgreSQL's state is not on the HDD, or postgresql does not require it")
        (lib.optionalString (
          !(onHdd config.services.postgresqlBackup.location)
          || !requiresHdd backupUnit config.services.postgresqlBackup.location
        ) "postgresqlBackup.location is not on the HDD, or ${backupUnit} does not require it")
      ];
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        homelab-immich-wiring =
          if failures == [ ] then
            pkgs.runCommand "homelab-immich-wiring" { } "touch $out"
          else
            throw "homelab-immich-wiring failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
