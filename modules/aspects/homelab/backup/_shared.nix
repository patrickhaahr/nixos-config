{ self }:
rec {
  mountPoint = "/mnt/backup";
  dataDir = "${mountPoint}/repos";
  listenAddress = "127.0.0.1:8000";
  textfileDir = "/var/lib/node-exporter-textfile";
  staleHours = 26;
  fullPercent = 90;
  copyRoot = "/mnt/backup";
  maintenanceKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDKb2B/gr2il3y8/lD/n3EQ+5UI92oNwsf3tww5HaJji nika-backup-maintenance";
  zazaHostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAfC9GnN2ZyH0nxl9xDUd1HqjNOgG7DPhiq9E6JWmI+I";
  sftpMatch = ''
    Match User restic
      ChrootDirectory ${mountPoint}
      ForceCommand internal-sftp -u 0077
      AuthenticationMethods publickey
      PermitTTY no
      PermitTunnel no
      AllowTcpForwarding no
      AllowAgentForwarding no
      X11Forwarding no
  '';
  backupClients =
    lib:
    lib.attrNames (
      lib.filterAttrs (
        _: host: lib.hasAttrByPath [ "homelab" "backup" "paths" ] host.config
      ) self.nixosConfigurations
    );
  monitoredClients =
    lib:
    lib.filter (host: self.nixosConfigurations.${host}.config.homelab.monitored) (backupClients lib);
  watchedHosts =
    lib: server:
    lib.filterAttrs (
      name: host:
      name != server
      && host.config.services.prometheus.exporters.node.enable
      && lib.hasAttrByPath [ "homelab" "monitored" ] host.config
      && host.config.homelab.monitored
    ) self.nixosConfigurations;
  nodeJob = host: "node-${host}";
  hostRules =
    lib: host: c:
    let
      job = nodeJob host;
    in
    [
      (rule {
        uid = "${host}-down";
        title = "${host} down";
        expr = "1 - up{job=\"${job}\"}";
        threshold = 0;
        for = "5m";
        summary = "Prometheus on zaza cannot scrape ${host}'s node exporter.";
      })
    ]
    ++ lib.mapAttrsToList (
      name: partition:
      rule {
        uid = "${host}-${name}-unmounted";
        title = "${host} ${name} not mounted";
        expr = "max(up{job=\"${job}\"}) * (1 - (count(node_filesystem_size_bytes{job=\"${job}\",mountpoint=\"${partition.mountPoint}\"}) or vector(0)))";
        threshold = 0;
        for = "5m";
        summary = "${host} is up but ${partition.mountPoint} is not mounted.";
      }
    ) (c.dataDisks.partitions or { });
  rule =
    {
      uid,
      title,
      expr,
      threshold,
      summary,
      for ? "0s",
    }:
    {
      inherit uid title;
      condition = "C";
      data = [
        {
          refId = "A";
          datasourceUid = "prometheus";
          relativeTimeRange = {
            from = 600;
            to = 0;
          };
          model = {
            inherit expr;
            instant = true;
            refId = "A";
          };
        }
        {
          refId = "B";
          datasourceUid = "__expr__";
          model = {
            type = "reduce";
            expression = "A";
            reducer = "last";
            refId = "B";
          };
        }
        {
          refId = "C";
          datasourceUid = "__expr__";
          model = {
            type = "threshold";
            expression = "B";
            conditions = [
              {
                evaluator = {
                  type = "gt";
                  params = [ threshold ];
                };
              }
            ];
            refId = "C";
          };
        }
      ];
      noDataState = "Alerting";
      execErrState = "Alerting";
      inherit for;
      annotations.summary = summary;
    };
}
