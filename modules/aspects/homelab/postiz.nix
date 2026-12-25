{ self, ... }:
let
  port = 4007;
  bridgeAddress = "10.88.0.1";
  image = "ghcr.io/gitroomhq/postiz-app:v2.31.0@sha256:60ea50479116d319b1feda4a74398492c251a5cae0cc1b9a1889ca64aa017397";
  uploads = "/var/lib/postiz/uploads";
  backendPorts = [
    5432
    6379
    7233
  ];
in
{
  flake.modules.nixos.homelab-postiz =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      origin = "https://postiz.${config.homelab.domain}";
      dumps = config.services.postgresqlBackup.location;
      schema = "${pkgs.temporal}/share/schema/postgresql/v12";
      sqlTool = "${pkgs.temporal}/bin/temporal-sql-tool --plugin postgres12 --ep 127.0.0.1 -p 5432 -u temporal";
      setupSchema = db: dir: ''
        ${sqlTool} --db ${db} setup-schema -v 0.0 || true
        ${sqlTool} --db ${db} update-schema -d ${schema}/${dir}/versioned
      '';
    in
    {
      imports = [
        self.modules.nixos.homelab-podman
        self.modules.nixos.homelab-backup-client
      ];

      sops.secrets = {
        postiz_jwt_secret = { };
        postiz_postgres_password.owner = "postgres";
        postiz_redis_password = {
          owner = "redis-postiz";
        };
        postiz_encryption_key = { };
      };
      sops.templates."postiz.env" = {
        restartUnits = [ "podman-postiz.service" ];
        content = ''
          JWT_SECRET=${config.sops.placeholder.postiz_jwt_secret}
          DATABASE_URL=postgresql://postiz:${config.sops.placeholder.postiz_postgres_password}@${bridgeAddress}:5432/postiz
          REDIS_URL=redis://:${config.sops.placeholder.postiz_redis_password}@${bridgeAddress}:6379
          ENCRYPTION_KEY=${config.sops.placeholder.postiz_encryption_key}
        '';
      };

      systemd.tmpfiles.rules = [
        "d /var/lib/postiz 0755 root root -"
        "d ${uploads} 0755 root root -"
      ];

      services = {
        postgresql = {
          enable = true;
          enableTCPIP = true;
          ensureDatabases = [
            "postiz"
            "temporal"
            "temporal_visibility"
          ];
          ensureUsers = [
            {
              name = "postiz";
              ensureDBOwnership = true;
            }
            {
              name = "temporal";
              ensureDBOwnership = true;
            }
          ];
          authentication = ''
            local all postgres peer map=postgres
            local all all peer
            host postiz postiz 127.0.0.1/32 scram-sha-256
            host postiz postiz 10.88.0.0/16 scram-sha-256
            host temporal temporal 127.0.0.1/32 trust
            host temporal_visibility temporal 127.0.0.1/32 trust
          '';
        };

        postgresqlBackup = {
          enable = true;
          databases = [
            "postiz"
            "temporal"
            "temporal_visibility"
          ];
          compression = "zstd";
          startAt = [ ];
        };

        redis.servers.postiz = {
          enable = true;
          bind = null;
          port = 6379;
          requirePassFile = config.sops.secrets.postiz_redis_password.path;
        };

        temporal = {
          enable = true;
          settings = {
            log = {
              stdout = true;
              level = "info";
            };
            persistence = {
              defaultStore = "default";
              visibilityStore = "visibility";
              numHistoryShards = 128;
              datastores = {
                default.sql = {
                  pluginName = "postgres12";
                  databaseName = "temporal";
                  connectAddr = "127.0.0.1:5432";
                  connectProtocol = "tcp";
                  user = "temporal";
                  password = "";
                  maxConns = 20;
                  maxIdleConns = 20;
                  maxConnLifetime = "1h";
                };
                visibility.sql = {
                  pluginName = "postgres12";
                  databaseName = "temporal_visibility";
                  connectAddr = "127.0.0.1:5432";
                  connectProtocol = "tcp";
                  user = "temporal";
                  password = "";
                  maxConns = 10;
                  maxIdleConns = 10;
                  maxConnLifetime = "1h";
                };
              };
            };
            services = {
              frontend.rpc = {
                grpcPort = 7233;
                membershipPort = 6933;
                bindOnIP = "0.0.0.0";
                httpPort = 7243;
              };
              matching.rpc = {
                grpcPort = 7235;
                membershipPort = 6935;
                bindOnLocalHost = true;
              };
              history.rpc = {
                grpcPort = 7234;
                membershipPort = 6934;
                bindOnLocalHost = true;
              };
              worker.rpc = {
                grpcPort = 7239;
                membershipPort = 6939;
                bindOnLocalHost = true;
              };
            };
            clusterMetadata = {
              enableGlobalNamespace = false;
              failoverVersionIncrement = 10;
              masterClusterName = "active";
              currentClusterName = "active";
              clusterInformation.active = {
                enabled = true;
                initialFailoverVersion = 1;
                rpcName = "frontend";
                rpcAddress = "127.0.0.1:7233";
                httpAddress = "127.0.0.1:7243";
              };
            };
            dcRedirectionPolicy.policy = "noop";
            global.membership.broadcastAddress = "127.0.0.1";
            archival = {
              history.state = "disabled";
              visibility.state = "disabled";
            };
          };
        };

        nginx.virtualHosts."postiz.${config.homelab.domain}".locations."/" = {
          proxyPass = "http://127.0.0.1:${toString port}";
          proxyWebsockets = true;
          extraConfig = ''
            ${config.homelab.privateClientsOnly}
            client_max_body_size 100M;
          '';
        };
      };

      virtualisation.oci-containers.containers.postiz = {
        inherit image;
        ports = [ "127.0.0.1:${toString port}:5000" ];
        volumes = [ "${uploads}:/uploads" ];
        environmentFiles = [ config.sops.templates."postiz.env".path ];
        environment = {
          MAIN_URL = origin;
          FRONTEND_URL = origin;
          NEXT_PUBLIC_BACKEND_URL = "${origin}/api";
          BACKEND_INTERNAL_URL = "http://localhost:3000";
          TEMPORAL_ADDRESS = "${bridgeAddress}:7233";
          TEMPORAL_NAMESPACE = "default";
          IS_GENERAL = "true";
          DISALLOW_PLUS = "true";
          DISABLE_REGISTRATION = "false";
          RUN_CRON = "true";
          STORAGE_PROVIDER = "local";
          UPLOAD_DIRECTORY = "/uploads";
          NEXT_PUBLIC_UPLOAD_STATIC_DIRECTORY = "/uploads";
          ENCRYPTION_PROVIDER = "local";
          API_LIMIT = "30";
        };
      };

      networking.firewall.interfaces.podman0.allowedTCPPorts = backendPorts;

      homelab.backup = {
        paths = [
          uploads
          dumps
        ];
        exclude = [
          "${dumps}/*.prev.sql*"
          "${dumps}/*.in-progress.sql*"
        ];
        prepare = "${config.systemd.package}/bin/systemctl start postgresqlBackup-postiz.service postgresqlBackup-temporal.service postgresqlBackup-temporal_visibility.service";
      };

      systemd.services = {
        postiz-db-setup = {
          description = "Postiz database password and Temporal database ownership";
          after = [
            "postgresql.service"
            "postgresql-setup.service"
          ];
          requires = [
            "postgresql.service"
            "postgresql-setup.service"
          ];
          before = [
            "temporal-schema.service"
            "podman-postiz.service"
          ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = "postgres";
          };
          path = [
            config.services.postgresql.package
            pkgs.coreutils
          ];
          script = ''
            set -euo pipefail
            password=$(cat ${config.sops.secrets.postiz_postgres_password.path})
            ${lib.getExe' config.services.postgresql.package "psql"} -v ON_ERROR_STOP=1 --dbname=postgres <<SQL
            ALTER USER postiz PASSWORD '$password';
            ALTER DATABASE temporal OWNER TO temporal;
            ALTER DATABASE temporal_visibility OWNER TO temporal;
            GRANT ALL PRIVILEGES ON DATABASE temporal TO temporal;
            GRANT ALL PRIVILEGES ON DATABASE temporal_visibility TO temporal;
            SQL
          '';
        };

        temporal-schema = {
          description = "Temporal PostgreSQL schema";
          after = [
            "postiz-db-setup.service"
            "postgresql.service"
          ];
          requires = [
            "postiz-db-setup.service"
            "postgresql.service"
          ];
          before = [ "temporal.service" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = "postgres";
          };
          path = [
            pkgs.temporal
            config.services.postgresql.package
          ];
          script = ''
            set -euo pipefail
            ${setupSchema "temporal" "temporal"}
            ${setupSchema "temporal_visibility" "visibility"}
          '';
        };

        temporal = {
          after = [
            "temporal-schema.service"
            "postgresql.service"
          ];
          requires = [
            "temporal-schema.service"
            "postgresql.service"
          ];
        };

        temporal-namespace = {
          description = "Temporal default namespace";
          after = [ "temporal.service" ];
          requires = [ "temporal.service" ];
          before = [ "podman-postiz.service" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          path = [ pkgs.temporal-cli ];
          script = ''
            set -euo pipefail
            for _ in $(seq 1 60); do
              if temporal operator cluster health --address 127.0.0.1:7233 >/dev/null 2>&1; then
                break
              fi
              sleep 1
            done
            temporal operator cluster health --address 127.0.0.1:7233
            if ! temporal operator namespace describe --namespace default --address 127.0.0.1:7233 >/dev/null 2>&1; then
              temporal operator namespace create --namespace default --retention 72h --address 127.0.0.1:7233
            fi
          '';
        };

        podman-postiz = {
          after = [
            "temporal-namespace.service"
            "redis-postiz.service"
            "postiz-db-setup.service"
          ];
          requires = [
            "temporal-namespace.service"
            "redis-postiz.service"
            "postiz-db-setup.service"
          ];
        };
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      config = self.nixosConfigurations.zaza.config;
      firewall = config.networking.firewall;
      vhost = config.services.nginx.virtualHosts."postiz.${config.homelab.domain}";
      dumps = config.services.postgresqlBackup.location;
      openBeyondBridge =
        backend:
        lib.elem backend firewall.allowedTCPPorts
        || lib.any (
          name: name != "podman0" && lib.elem backend firewall.interfaces.${name}.allowedTCPPorts
        ) (lib.attrNames firewall.interfaces);
      failures =
        lib.optional (lib.any (published: !lib.hasPrefix "127.0.0.1:" published)
          config.virtualisation.oci-containers.containers.postiz.ports
        ) "postiz is published beyond 127.0.0.1"
        ++ lib.optional (
          lib.elem port firewall.allowedTCPPorts
          || lib.any (iface: lib.elem port iface.allowedTCPPorts) (lib.attrValues firewall.interfaces)
        ) "postiz's port ${toString port} is open in the firewall"
        ++ lib.optional (
          !lib.hasInfix config.homelab.privateClientsOnly vhost.locations."/".extraConfig
        ) "postiz admits more than private clients"
        ++ map (backend: "postiz backend port ${toString backend} is open beyond podman0") (
          lib.filter openBeyondBridge backendPorts
        )
        ++ lib.optional (
          !(lib.all (backend: lib.elem backend firewall.interfaces.podman0.allowedTCPPorts) backendPorts)
        ) "postiz backend ports are not open on podman0"
        ++ lib.optional (!lib.elem uploads config.homelab.backup.paths) "postiz uploads are not backed up"
        ++ lib.optional (
          !lib.elem dumps config.homelab.backup.paths
        ) "postiz database dumps are not backed up";
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        homelab-postiz-wiring =
          if failures == [ ] then
            pkgs.runCommand "homelab-postiz-wiring" { } "touch $out"
          else
            throw "homelab-postiz-wiring failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
