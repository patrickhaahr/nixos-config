{ self, ... }:
{

  flake.modules.nixos.homelab-firecrawl =
    { config, ... }:
    let
      apiPort = 3002;
      firecrawlImage = "ghcr.io/firecrawl/firecrawl:latest@sha256:81a47540db544882c279c23730a9d8d786fb08b6cdc6cc0563463dbe790f056b";

      common.environmentFiles = [ config.sops.templates."firecrawl.env".path ];

      firecrawlProcess =
        group: script: heap:
        common
        // {
          image = firecrawlImage;
          entrypoint = "node";
          cmd = [
            "--max-old-space-size=${toString heap}"
            script
          ];
          environment = {
            HOST = "0.0.0.0";
            FLY_PROCESS_GROUP = group;
            REDIS_URL = "redis://redis:6379";
            REDIS_RATE_LIMIT_URL = "redis://redis:6379";
            PLAYWRIGHT_MICROSERVICE_URL = "http://playwright-service:3000/scrape";
            SEARXNG_ENDPOINT = "https://${config.services.searx.domain}/";
            USE_DB_AUTHENTICATION = "false";
            ENV = "production";
            LOGGING_LEVEL = "INFO";
          };
          dependsOn = [
            "firecrawl-redis"
            "firecrawl-postgres"
            "firecrawl-playwright"
          ];
        };

      containers = {
        firecrawl-api = firecrawlProcess "app" "dist/src/index.js" 6144 // {
          ports = [ "127.0.0.1:${toString apiPort}:${toString apiPort}" ];
        };
        firecrawl-worker = firecrawlProcess "worker" "dist/src/services/queue-worker.js" 3072;
        firecrawl-nuq-worker = firecrawlProcess "nuq-worker" "dist/src/services/worker/nuq-worker.js" 3072;

        firecrawl-playwright = common // {
          image = "ghcr.io/firecrawl/playwright-service:latest@sha256:937fd57c1f093a2117d40ce0493bee4c9743ecc37f79564653b67425750903d6";
          environment = {
            PORT = "3000";
            ALLOW_LOCAL_WEBHOOKS = "false";
          };
          extraOptions = [ "--network-alias=playwright-service" ];
        };

        firecrawl-postgres = common // {
          image = "ghcr.io/firecrawl/nuq-postgres:latest@sha256:c2e33ff3b8d462800132cb4d9d00ea0069fb046784a85b471293931386b35fc5";
          environment = {
            POSTGRES_USER = "postgres";
            POSTGRES_DB = "postgres";
          };
          volumes = [ "firecrawl-postgres:/var/lib/postgresql/data" ];
          extraOptions = [ "--network-alias=nuq-postgres" ];
        };

        firecrawl-redis = {
          image = "docker.io/library/redis:alpine@sha256:7c001f908c1ff6b7cb87fabf75dce17abea4de0f4a4a1e26d94a43a7c2a4ddb2";
          extraOptions = [ "--network-alias=redis" ];
        };
      };
    in
    {
      imports = [ self.modules.nixos.homelab-podman ];

      sops.secrets = {
        firecrawl_bull_auth_key = { };
        firecrawl_postgres_password = { };
      };
      sops.templates."firecrawl.env".content = ''
        BULL_AUTH_KEY=${config.sops.placeholder.firecrawl_bull_auth_key}
        POSTGRES_PASSWORD=${config.sops.placeholder.firecrawl_postgres_password}
        NUQ_DATABASE_URL=postgresql://postgres:${config.sops.placeholder.firecrawl_postgres_password}@nuq-postgres:5432/postgres
      '';

      virtualisation.oci-containers.containers = containers;

      homelab.podmanNetworks.firecrawl = builtins.attrNames containers;

      services.nginx.virtualHosts."firecrawl.${config.homelab.domain}".locations."/".proxyPass =
        "http://127.0.0.1:${toString apiPort}";
    };
}
