{ self, ... }:
let
  mountPoint = "/mnt/backup";
  dataDir = "${mountPoint}/repos";
  listenAddress = "127.0.0.1:8000";
in
{
  flake.modules.nixos.homelab-backup-server =
    {
      config,
      pkgs,
      lib,
      utils,
      ...
    }:
    let
      mountUnit = "${utils.escapeSystemdPath mountPoint}.mount";
    in
    {
      imports = [ self.modules.nixos.sops ];

      sops.secrets.restic_htpasswd = {
        owner = "restic";
        restartUnits = [ "restic-rest-server.service" ];
      };

      services.restic.server = {
        enable = true;
        inherit dataDir listenAddress;
        appendOnly = true;
        htpasswd-file = config.sops.secrets.restic_htpasswd.path;
        extraFlags = [ "--private-repos" ];
      };

      users.users.restic = {
        home = lib.mkForce "/var/empty";
        createHome = lib.mkForce false;
      };

      systemd.services.restic-repos-dir = {
        description = "Create the restic repository directory on the backup partition";
        requires = [ mountUnit ];
        after = [ mountUnit ];
        unitConfig.ConditionPathIsMountPoint = mountPoint;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${pkgs.coreutils}/bin/install -d -o restic -g restic -m 0700 ${dataDir}";
        };
      };

      systemd.services.restic-rest-server = {
        requires = [ "restic-repos-dir.service" ];
        after = [ "restic-repos-dir.service" ];
        unitConfig.RequiresMountsFor = mountPoint;
      };

      services.nginx.virtualHosts."backup.${config.homelab.domain}".locations."/" = {
        proxyPass = "http://${listenAddress}";
        extraConfig = ''
          ${config.homelab.privateClientsOnly}
          client_max_body_size 0;
          proxy_request_buffering off;
        '';
      };
    };

  flake.modules.nixos.homelab-backup-client =
    { config, lib, ... }:
    let
      server = self.nixosConfigurations.zaza.config.homelab.domain;
    in
    {
      imports = [ self.modules.nixos.sops ];

      options.homelab.backup.paths = lib.mkOption {
        type = lib.types.listOf lib.types.path;
        description = "Paths this host backs up nightly into its own repository on zaza's rest-server.";
      };

      config = {
        sops.secrets = {
          restic_password = { };
          restic_rest_env = { };
        };

        services.restic.backups.${config.networking.hostName} = {
          repository = "rest:https://backup.${server}/${config.networking.hostName}/";
          passwordFile = config.sops.secrets.restic_password.path;
          environmentFile = config.sops.secrets.restic_rest_env.path;
          initialize = true;
          inherit (config.homelab.backup) paths;
          timerConfig = {
            OnCalendar = "03:30";
            Persistent = true;
            RandomizedDelaySec = "30m";
          };
        };
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      servers = lib.filterAttrs (
        _: host: host.config.services.restic.server.enable
      ) self.nixosConfigurations;

      problems =
        host: c:
        let
          server = c.services.restic.server;
          unit = c.systemd.services.restic-rest-server;
          execStart = unit.serviceConfig.ExecStart;
          at = "${host}: restic rest-server";
        in
        lib.optional (!server.appendOnly) "${at} is not append-only"
        ++ lib.optional (
          !server.privateRepos && !lib.hasInfix "--private-repos" execStart
        ) "${at} does not use private repos"
        ++ lib.optional (
          !lib.hasPrefix "127.0.0.1:" server.listenAddress
        ) "${at} does not listen on loopback"
        ++ lib.optional (server.dataDir != dataDir) "${at} keeps data outside ${dataDir}"
        ++ lib.optional (
          !lib.elem mountPoint (lib.toList (unit.unitConfig.RequiresMountsFor or [ ]))
        ) "${at} does not require ${mountPoint}"
        ++ lib.optional c.users.users.restic.createHome "${at}: the restic user creates its home"
        ++ lib.optional (lib.any (lib.hasInfix dataDir) c.systemd.tmpfiles.rules) "${at}: tmpfiles write under ${dataDir}";

      failures = lib.concatLists (lib.mapAttrsToList (host: h: problems host h.config) servers);
    in
    {
      checks.backup-server =
        if failures == [ ] then
          pkgs.runCommand "backup-server" { } "touch $out"
        else
          throw "backup-server check failed:\n${lib.concatStringsSep "\n" failures}";
    };
}
