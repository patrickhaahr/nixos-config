{ self, ... }:
{
  flake.modules.nixos.homelab-forgejo =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.forgejo;
      inherit (cfg) stateDir user;
      domain = "forgejo.haahr.me";
      httpPort = 3300;
      sshPort = 2222;
      secret = name: {
        sopsFile = ../../../secrets/${config.networking.hostName}-forgejo.yaml;
        owner = user;
        restartUnits = [ "forgejo.service" ];
        key = name;
      };
    in
    {
      imports = [
        self.modules.nixos.sops
        self.modules.nixos.homelab-backup-client
      ];

      homelab.backup = {
        paths = [ stateDir ];
        exclude = map (dir: "${stateDir}/${dir}") [
          "indexers"
          "queues"
          "data/sessions"
          "data/tmp"
        ];
        sqlite.forgejo = {
          inherit (cfg.database) path;
          inherit user;
        };
      };

      sops.secrets = {
        forgejo_secret_key = secret "secret_key";
        forgejo_internal_token = secret "internal_token";
        forgejo_oauth2_jwt_secret = secret "oauth2_jwt_secret";
        forgejo_lfs_jwt_secret = secret "lfs_jwt_secret";
      };

      users = {
        users.git = {
          uid = 900;
          isSystemUser = true;
          group = "git";
        };
        groups.git.gid = 900;
      };

      services.forgejo = {
        enable = true;
        package = pkgs.forgejo;
        user = "git";
        group = "git";
        repositoryRoot = "${stateDir}/git/repositories";
        database.path = "${stateDir}/data/gitea.db";
        lfs = {
          enable = true;
          contentDir = "${stateDir}/git/lfs";
        };

        secrets = {
          security = {
            SECRET_KEY = lib.mkForce config.sops.secrets.forgejo_secret_key.path;
            INTERNAL_TOKEN = lib.mkForce config.sops.secrets.forgejo_internal_token.path;
          };
          oauth2.JWT_SECRET = lib.mkForce config.sops.secrets.forgejo_oauth2_jwt_secret.path;
          server.LFS_JWT_SECRET = lib.mkForce config.sops.secrets.forgejo_lfs_jwt_secret.path;
        };

        settings = {
          DEFAULT = {
            APP_NAME = "Forgejo";
            APP_SLOGAN = "Beyond coding. We Forge.";
          };

          server = {
            DOMAIN = domain;
            ROOT_URL = "https://${domain}/";
            HTTP_ADDR = "127.0.0.1";
            HTTP_PORT = httpPort;
            APP_DATA_PATH = stateDir;
            OFFLINE_MODE = false;
            START_SSH_SERVER = true;
            SSH_DOMAIN = domain;
            SSH_PORT = sshPort;
            SSH_LISTEN_PORT = sshPort;
            BUILTIN_SSH_SERVER_USER = user;
            SSH_SERVER_HOST_KEYS = "${stateDir}/ssh/gitea.rsa";
          };

          database.LOG_SQL = false;

          session = {
            PROVIDER = "file";
            PROVIDER_CONFIG = "${stateDir}/data/sessions";
            COOKIE_SECURE = true;
          };

          picture = {
            AVATAR_UPLOAD_PATH = "${stateDir}/data/avatars";
            REPOSITORY_AVATAR_UPLOAD_PATH = "${stateDir}/data/repo-avatars";
          };

          attachment.PATH = "${stateDir}/data/attachments";

          log.MODE = "console";

          security = {
            PASSWORD_HASH_ALGO = "argon2";
            REVERSE_PROXY_LIMIT = 1;
            REVERSE_PROXY_TRUSTED_PROXIES = "127.0.0.1/32,::1/128";
          };

          service = {
            DISABLE_REGISTRATION = true;
            REQUIRE_SIGNIN_VIEW = true;
            REGISTER_EMAIL_CONFIRM = false;
            ENABLE_NOTIFY_MAIL = false;
            ALLOW_ONLY_EXTERNAL_REGISTRATION = false;
            ENABLE_CAPTCHA = false;
            DEFAULT_KEEP_EMAIL_PRIVATE = true;
            DEFAULT_ALLOW_CREATE_ORGANIZATION = false;
            DEFAULT_ENABLE_TIMETRACKING = true;
            NO_REPLY_ADDRESS = "noreply.${domain}";
          };

          repository.DEFAULT_BRANCH = "master";
          "repository.pull-request".DEFAULT_MERGE_STYLE = "merge";
          "repository.signing".DEFAULT_TRUST_MODEL = "committer";

          mailer.ENABLED = false;

          openid = {
            ENABLE_OPENID_SIGNIN = false;
            ENABLE_OPENID_SIGNUP = false;
          };

          "cron.update_checker".ENABLED = true;

          migrations = {
            ALLOW_LOCALNETWORKS = false;
            ALLOWED_DOMAINS = lib.concatStringsSep "," [
              "github.com"
              "api.github.com"
              "codeload.github.com"
              "objects.githubusercontent.com"
              "release-assets.githubusercontent.com"
            ];
          };
        };
      };

      systemd.services.forgejo.serviceConfig.MemoryDenyWriteExecute = lib.mkForce false;

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ sshPort ];

      services.nginx.virtualHosts.${domain}.locations."/" = {
        proxyPass = "http://127.0.0.1:${toString httpPort}";
        extraConfig = ''
          client_max_body_size 0;
          proxy_request_buffering off;
        '';
      };
    };
}
