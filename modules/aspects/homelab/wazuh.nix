{ self, ... }:
{

  flake.modules.nixos.homelab-wazuh =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let

      version = "5.0.0";
      managerScript = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/wazuh/wazuh-docker/v${version}/build-docker-images/wazuh-manager/config/entrypoint.sh";
        hash = "sha256-cQpf7shqDDHFrP84yp5Fsia+3RA13bn+KshdCHr815M=";
      };
      managerEntrypoint = pkgs.runCommand "wazuh-manager-entrypoint" { } ''
        substitute ${managerScript} "$out" \
          --replace-fail 'STATUS_TIMEOUT=5' 'STATUS_TIMEOUT=30' \
          --replace-fail 'status_rc=$?' 'status_rc=$?
            if [ "$status_rc" -ne 0 ]; then
                echo "Wazuh status check failed (exit $status_rc, timeout ''${STATUS_TIMEOUT}s): $status_output" >&2
            fi'
        chmod +x "$out"
      '';
      certTool = pkgs.fetchurl {
        url = "https://packages.wazuh.com/production/${lib.versions.major version}.x/installation-assistant/wazuh-certs-tool-${version}.sh";
        hash = "sha256-CHrXC5peWAHJlY5SXxprK0Sx9NiyTvKRxNw3QmYS3oo=";
      };
      certConfig = pkgs.writeText "config.yml" ''
        nodes:
          indexer:
            - name: wazuh.indexer
              dns: wazuh.indexer
          manager:
            - name: wazuh.manager
              dns:
                - wazuh.manager
                - ${config.networking.hostName}
                - ${config.networking.hostName}.taila757c4.ts.net
          dashboard:
            - name: wazuh.dashboard
              dns: wazuh.dashboard
      '';
      stateDir = "/var/lib/wazuh";
      certs = "${stateDir}/wazuh-certificates";
      dashboardPort = 5601;
      credentials = {
        indexer = [
          "indexer_admin"
          "indexer_kibanaserver"
          "indexer_manager"
        ];
        manager = [
          "indexer_manager"
          "manager_api"
          "manager_wui"
        ];
        dashboard = [
          "indexer_kibanaserver"
          "manager_wui"
        ];
      };
      secretName = name: "wazuh_${name}_password";
      containers = {
        wazuh-indexer = {
          image = "docker.io/wazuh/wazuh-indexer:5.0.0@sha256:1be5e14fe24ad87935f8f7fd1b8a801ccb3829dac61ad7d2299ca508fd34d61e";
          environment = {
            OPENSEARCH_JAVA_OPTS = "-Xms1g -Xmx1g";
            "cluster.initial_cluster_manager_nodes" = "wazuh.indexer";
            "discovery.seed_hosts" = "wazuh.indexer";
            "network.host" = "0.0.0.0";
            "node.max_local_storage_nodes" = "1";
            "node.name" = "wazuh.indexer";
            "plugins.security.allow_default_init_securityindex" = "true";
          };
          volumes = [
            "wazuh-indexer-data:/var/lib/wazuh-indexer"
            "${config.sops.templates."wazuh-indexer.env".path}:/run/secrets/wazuh-credentials:ro"
            "${certs}/root-ca.pem:/usr/share/wazuh-indexer/config/certs/root-ca.pem:ro"
            "${certs}/wazuh.indexer.pem:/usr/share/wazuh-indexer/config/certs/indexer.pem:ro"
            "${certs}/wazuh.indexer-key.pem:/usr/share/wazuh-indexer/config/certs/indexer-key.pem:ro"
            "${certs}/admin.pem:/usr/share/wazuh-indexer/config/certs/admin.pem:ro"
            "${certs}/admin-key.pem:/usr/share/wazuh-indexer/config/certs/admin-key.pem:ro"
          ];
          extraOptions = [
            "--hostname=wazuh.indexer"
            "--network-alias=wazuh.indexer"
            "--ulimit=memlock=-1:-1"
          ];
        };
        wazuh-manager = {
          image = "docker.io/wazuh/wazuh-manager:5.0.0@sha256:ae653083a01e0cd7c442e21e903e1f55184a331ef9269ecbbafee8866ad4c171";
          dependsOn = [ "wazuh-indexer" ];
          environment = {
            WAZUH_CLUSTER_BIND_ADDR = "wazuh.manager";
            WAZUH_CLUSTER_NODES = "wazuh.manager";
            WAZUH_INDEXER_HOSTS = "wazuh.indexer:9200";
            WAZUH_NODE_NAME = "manager";
          };
          ports = [
            "1514:1514"
            "1515:1515"
            "1517:1517"
          ];
          volumes = [
            "${managerEntrypoint}:/entrypoint.sh:ro"
            "wazuh-api-configuration:/var/wazuh-manager/api/configuration"
            "wazuh-data:/var/wazuh-manager/data"
            "wazuh-etc:/etc/wazuh-manager"
            "wazuh-logs:/var/wazuh-manager/logs"
            "wazuh-multigroups:/var/wazuh-manager/var/multigroups"
            "wazuh-queue:/var/wazuh-manager/queue"
            "${config.sops.templates."wazuh-manager.env".path}:/run/secrets/wazuh-credentials:ro"
            "${certs}/root-ca.pem:/etc/wazuh-manager/ca/root-ca.pem:ro"
            "${certs}/root-ca.pem:/etc/wazuh-manager/certs/root-ca.pem:ro"
            "${certs}/root-ca.pem:/etc/wazuh-manager/certs/indexer-ca.pem:ro"
            "${certs}/wazuh.manager-remoted.pem:/etc/wazuh-manager/certs/remoted.pem:ro"
            "${certs}/wazuh.manager-remoted-key.pem:/etc/wazuh-manager/certs/remoted-key.pem:ro"
            "${certs}/wazuh.manager-apid.pem:/etc/wazuh-manager/certs/apid.pem:ro"
            "${certs}/wazuh.manager-apid-key.pem:/etc/wazuh-manager/certs/apid-key.pem:ro"
          ];
          extraOptions = [
            "--hostname=wazuh.manager"
            "--network-alias=wazuh.manager"
          ];
        };
        wazuh-dashboard = {
          image = "docker.io/wazuh/wazuh-dashboard:5.0.0@sha256:8cada682eeda00c522f2926ee7e4a944db0a8e145c72d4021f251da09fea2db1";
          dependsOn = [
            "wazuh-indexer"
            "wazuh-manager"
          ];
          environment = {
            OPENSEARCH_HOSTS = "https://wazuh.indexer:9200";
            SERVER_HOST = "0.0.0.0";
            SERVER_PORT = toString dashboardPort;
            SERVER_SSL_ENABLED = "false";
            WAZUH_API_URL = "https://wazuh.manager";
          };
          ports = [
            "127.0.0.1:${toString dashboardPort}:${toString dashboardPort}"
          ];
          volumes = [
            "wazuh-dashboard-config:/usr/share/wazuh-dashboard/config"
            "wazuh-dashboard-custom:/usr/share/wazuh-dashboard/plugins/wazuh/public/assets/custom"
            "${config.sops.templates."wazuh-dashboard.env".path}:/run/secrets/wazuh-credentials:ro"
            "${certs}/root-ca.pem:/usr/share/wazuh-dashboard/config/certs/indexer-ca.pem:ro"
            "${certs}/root-ca.pem:/usr/share/wazuh-dashboard/config/certs/manager-ca.pem:ro"
            "${certs}/wazuh.dashboard.pem:/usr/share/wazuh-dashboard/config/certs/dashboard.pem:ro"
            "${certs}/wazuh.dashboard-key.pem:/usr/share/wazuh-dashboard/config/certs/dashboard-key.pem:ro"
          ];
          extraOptions = [
            "--hostname=wazuh.dashboard"
            "--network-alias=wazuh.dashboard"
          ];
        };
      };
    in
    {
      imports = [ self.modules.nixos.homelab-podman ];
      sops.secrets = lib.genAttrs (map secretName (
        lib.unique (lib.concatLists (lib.attrValues credentials))
      )) (_: { });
      sops.templates = lib.mapAttrs' (
        role: names:
        lib.nameValuePair "wazuh-${role}.env" {
          content = lib.concatMapStrings (
            name:
            let
              key = secretName name;
            in
            "${lib.toUpper key}=${config.sops.placeholder.${key}}\n"
          ) names;
        }
      ) credentials;
      virtualisation.oci-containers.containers = containers;
      homelab.podmanNetworks.wazuh = builtins.attrNames containers;

      systemd.services = {
        wazuh-setup = {
          description = "Wazuh certificates";
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            StateDirectory = "wazuh";
            WorkingDirectory = stateDir;
          };
          path = with pkgs; [
            bash
            coreutils
            findutils
            gawk
            gnugrep
            gnused
            openssl
          ];
          script = ''
            set -eu
            if [ ! -e ${certs}/root-ca.pem ]; then
              install -m 0600 ${certConfig} config.yml
              install -m 0700 ${certTool} wazuh-certs-tool.sh
              bash wazuh-certs-tool.sh -A
            fi
            chown 0:101 ${certs}/*
            chmod 0640 ${certs}/*
            chown 0:0 ${certs}/admin.pem ${certs}/admin-key.pem
            chmod 0600 ${certs}/admin.pem ${certs}/admin-key.pem
          '';
        };
      }
      // lib.genAttrs (map (name: "podman-${name}") (builtins.attrNames containers)) (_: {
        requires = [ "wazuh-setup.service" ];
        after = [ "wazuh-setup.service" ];
      });

      networking.firewall.allowedTCPPorts = [
        1514
        1515
        1517
      ];

      services.nginx.virtualHosts."wazuh.${config.homelab.domain}".locations."/" = {
        proxyPass = "http://127.0.0.1:${toString dashboardPort}";
        proxyWebsockets = true;
      };
    };
}
