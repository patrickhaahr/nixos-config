{ self, ... }:
{
  flake.modules.nixos.homelab-immich =
    { config, lib, ... }:
    let
      cfg = config.services.immich;
      dumps = config.services.postgresqlBackup.location;
      domains = [
        "immich.${config.homelab.domain}"
        "immich.haahr.me"
      ];
      upstream = "http://${cfg.host}:${toString cfg.port}";
      machineLearningHost = self.nixosConfigurations.zaza.config.homelab.domain;
    in
    {
      imports = [ self.modules.nixos.homelab-backup-client ];

      homelab.backup = {
        paths = [
          cfg.mediaLocation
          dumps
        ];
        exclude =
          map (dir: "${cfg.mediaLocation}/${dir}") [
            "thumbs"
            "encoded-video"
            "backups"
          ]
          ++ [
            "${dumps}/*.prev.sql*"
            "${dumps}/*.in-progress.sql*"
          ];
        prepare = "${config.systemd.package}/bin/systemctl start postgresqlBackup-${cfg.database.name}.service";
      };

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
          machine-learning.enable = false;
          settings = {
            server.externalDomain = "https://immich.haahr.me";
            storageTemplate.enabled = true;
          };
          environment.IMMICH_MACHINE_LEARNING_URL = lib.mkForce "https://immich-ml.${machineLearningHost}";
        };

        postgresqlBackup = {
          enable = true;
          databases = [ cfg.database.name ];
          compression = "zstd";
          startAt = [ ];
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

  flake.modules.nixos.homelab-immich-machine-learning =
    { config, ... }:
    let
      port = 3003;
    in
    {
      imports = [ self.modules.nixos.homelab-podman ];

      systemd.tmpfiles.settings.immich-machine-learning."/var/lib/immich-machine-learning".d.mode =
        "0700";

      virtualisation.oci-containers.containers.immich-machine-learning = {
        image = "ghcr.io/immich-app/immich-machine-learning:v4.0.1-cuda@sha256:2706febbca9f005b4eddb8c0e4dac827f627e510a6c68d8212acb24775cfd92f";
        ports = [ "127.0.0.1:${toString port}:3003" ];
        volumes = [ "/var/lib/immich-machine-learning:/cache" ];
        extraOptions = [ "--device=nvidia.com/gpu=all" ];
      };

      services.nginx.virtualHosts."immich-ml.${config.homelab.domain}".locations."/" = {
        proxyPass = "http://127.0.0.1:${toString port}";
        extraConfig = config.homelab.privateClientsOnly + ''
          client_max_body_size 100M;
          proxy_read_timeout 600s;
          proxy_send_timeout 600s;
        '';
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      config = self.nixosConfigurations.lili.config;
      cert = config.security.acme.certs.${config.homelab.domain};
      backupUnit = "postgresqlBackup-${config.services.immich.database.name}";
      backupLocation = config.services.postgresqlBackup.location;
      machineLearningImage =
        self.nixosConfigurations.zaza.config.virtualisation.oci-containers.containers.immich-machine-learning.image;
      machineLearningUrl = "https://immich-ml.${self.nixosConfigurations.zaza.config.homelab.domain}";
      strayMachineLearningUrls = lib.filterAttrs (_: url: url != machineLearningUrl) (
        lib.genAttrs [ "IMMICH_MACHINE_LEARNING_URL" "IMMICH_CONFIG_MACHINE_LEARNING_URLS" ] (
          name: config.services.immich.environment.${name} or machineLearningUrl
        )
      );
      failures = lib.filter (failure: failure != "") [
        (lib.optionalString (strayMachineLearningUrls != { })
          "lili's Immich environment overrides zaza's machine learning: ${builtins.toJSON strayMachineLearningUrls}"
        )
        (lib.optionalString
          (!lib.hasInfix ":v${config.services.immich.package.version}-cuda@" machineLearningImage)
          "zaza's machine-learning image ${machineLearningImage} is not lili's Immich ${config.services.immich.package.version}"
        )
        (lib.optionalString (
          !lib.elem "immich.haahr.me" cert.extraDomainNames
        ) "immich.haahr.me is not in lili's certificate")
        (lib.optionalString (
          !lib.any (state: lib.hasPrefix "${state.path}/" config.services.postgresql.dataDir) (
            lib.attrValues config.dataDisks.state
          )
        ) "PostgreSQL's ${config.services.postgresql.dataDir} is not under any data-disk state")
        (lib.optionalString (
          !lib.elem backupLocation (
            lib.toList (config.systemd.services.${backupUnit}.unitConfig.RequiresMountsFor or [ ])
          )
        ) "${backupUnit} does not require ${backupLocation}")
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
