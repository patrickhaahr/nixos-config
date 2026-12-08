{ self }:
rec {
  mountPoint = "/mnt/backup";
  dataDir = "${mountPoint}/repos";
  textfileDir = "/var/lib/node-exporter-textfile";
  fullPercent = 90;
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
      for = "5m";
      annotations.summary = summary;
    };
}
