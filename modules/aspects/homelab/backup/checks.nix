{ self, ... }:
let
  inherit (import ./_shared.nix { inherit self; })
    mountPoint
    dataDir
    textfileDir
    sftpMatch
    backupClients
    ;
in
{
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
          writer = c.systemd.services.backup-age.serviceConfig;
          ssh = c.services.openssh;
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
        ++ lib.optional (lib.any (lib.hasInfix dataDir) c.systemd.tmpfiles.rules) "${at}: tmpfiles write under ${dataDir}"
        ++ lib.optional (writer.User or null != "restic") "${host}: backup-age does not run as restic"
        ++ lib.optional (
          writer.ReadOnlyPaths or [ ] != [ mountPoint ] || writer.ProtectSystem or null != "strict"
        ) "${host}: backup-age can write to ${mountPoint}"
        ++ lib.optional (
          lib.hasPrefix "/home" textfileDir || lib.hasPrefix mountPoint textfileDir
        ) "${host}: the textfile directory is under /home or ${mountPoint}"
        ++ lib.optional (
          !lib.elem "--collector.textfile.directory=${textfileDir}" c.services.prometheus.exporters.node.extraFlags
        ) "${host}: the node exporter does not read ${textfileDir}"
        ++ lib.optional (
          !lib.elem "restic" ssh.settings.AllowUsers || !lib.hasInfix sftpMatch ssh.extraConfig
        ) "${host}: restic is not an SFTP-only user chrooted to ${mountPoint}";

      clientProblems =
        host: c:
        let
          at = "${host}: backup";
          job = c.services.restic.backups.${host};
          tree = c.homelab.mediaTree or null;
          overlapsTree = path: tree != null && (lib.hasPrefix tree path || lib.hasPrefix path tree);
          hdd = map (p: p.mountPoint) (lib.attrValues (c.dataDisks.partitions or { }));
          state = map (s: s.path) (lib.attrValues (c.dataDisks.state or { }));
          under = roots: path: lib.any (root: path == root || lib.hasPrefix "${root}/" path) roots;
        in
        lib.optional (job.pruneOpts != [ ]) "${at} prunes; only nika may"
        ++ lib.optional (!lib.elem "--retry-lock=30m" job.extraBackupArgs) "${at} does not retry locks"
        ++ map (path: "${at} includes ${path}, which overlaps the media tree") (
          lib.filter overlapsTree job.paths
        )
        ++ lib.optional (
          c.homelab.backup.healthcheck
          && !lib.hasInfix ''"$SERVICE_RESULT" = success'' job.backupCleanupCommand
        ) "${at}: the healthchecks.io ping is not gated on success"
        ++ lib.optionals (state != [ ]) (
          map (path: "${at}: ${path} is not on a data disk") (
            lib.filter (path: !under (hdd ++ state) path) job.paths
          )
        );

      failures =
        lib.concatLists (lib.mapAttrsToList (host: h: problems host h.config) servers)
        ++ lib.concatMap (host: clientProblems host self.nixosConfigurations.${host}.config) (
          backupClients lib
        );
    in
    {
      checks.backup-server =
        if failures == [ ] then
          pkgs.runCommand "backup-server" { } "touch $out"
        else
          throw "backup-server check failed:\n${lib.concatStringsSep "\n" failures}";
    };
}
