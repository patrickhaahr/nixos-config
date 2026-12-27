{ self, inputs, ... }:
let
  name = "yt-studio-mcp";
  socketDir = "/run/yt-studio-proxy";
  socket = "${socketDir}/mcp.sock";
  media = "/srv/yt-studio";
  serve = "serve --compact";
  studio = pkgs: pkgs.callPackage "${inputs.yt-studio-mcp}/nix/package.nix" { };
  python =
    pkgs:
    pkgs.python3.withPackages (ps: [
      ps.mcp_1
      ps.uvicorn
    ]);
in
{
  flake.modules.nixos.homelab-yt-studio =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      host = "yt-studio.${config.homelab.domain}";
      home = config.users.users.ph.home;
      binary = lib.getExe (studio pkgs);
    in
    {
      system.extraDependencies = [ inputs.yt-studio-mcp.outPath ];

      virtualisation.oci-containers.containers.executor = {
        environment.EXECUTOR_URL_ALLOW_HTTP_ORIGINS = builtins.toJSON [ "https://${host}" ];
        extraOptions = [ "--add-host=${host}:host-gateway" ];
      };

      services.nginx.virtualHosts.${host}.locations."= /mcp" = {
        proxyPass = "http://unix:${socket}";
        extraConfig = ''
          ${config.homelab.privateClientsOnly}
          access_log off;
          add_header Cache-Control "no-store" always;
          add_header X-Content-Type-Options nosniff always;
          client_max_body_size 4m;
          proxy_buffering off;
          proxy_next_upstream off;
          proxy_read_timeout 310s;
        '';
      };

      users.groups.${name} = { };
      users.users.${name} = {
        isSystemUser = true;
        group = name;
      };
      systemd.tmpfiles.rules = [
        "d ${socketDir} 2750 ${name} ${config.services.nginx.group} -"
        "d ${media} 2750 ph ${name} -"
      ];

      systemd.services.${name} = {
        description = "Private YouTube Studio MCP for Executor";
        wantedBy = [ "multi-user.target" ];
        environment = {
          XDG_CONFIG_HOME = "/run";
          SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
        };
        preStart = ''
          ${pkgs.coreutils}/bin/install -m0600 "$CREDENTIALS_DIRECTORY"/* "$RUNTIME_DIRECTORY/"
          ${binary} channels >/dev/null
        '';
        serviceConfig = {
          User = name;
          Group = name;
          LoadCredential = [
            "executor-key:${home}/.config/yt-studio-mcp-executor.key"
            "cityofwhy.json:${home}/.config/${name}/cityofwhy.json"
            "everytype.json:${home}/.config/${name}/everytype.json"
            "muninfootball.json:${home}/.config/${name}/muninfootball.json"
          ];
          ExecStart = "${python pkgs}/bin/python ${./gateway.py} ${host} ${socket} %t/${name}/executor-key ${binary} ${serve} --media-dir ${media}";
          RuntimeDirectory = name;
          RuntimeDirectoryMode = "0700";
          StateDirectory = name;
          StateDirectoryMode = "0700";
          BindPaths = [ "/var/lib/${name}:/run/${name}/uploads" ];
          ReadWritePaths = [ socketDir ];
          UMask = "0077";
          Restart = "on-failure";
          RestartSec = 5;
          NoNewPrivileges = true;
          PrivateTmp = true;
          PrivateDevices = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          RestrictAddressFamilies = [
            "AF_UNIX"
            "AF_INET"
            "AF_INET6"
          ];
          CapabilityBoundingSet = "";
          LimitCORE = 0;
          MemoryMax = "768M";
          TasksMax = 48;
        };
      };
    };

  perSystem =
    { pkgs, lib, ... }:
    let
      config = self.nixosConfigurations.zaza.config;
      host = "yt-studio.${config.homelab.domain}";
      nginx = config.services.nginx.virtualHosts.${host};
      location = nginx.locations."= /mcp";
      inherit (config.virtualisation.oci-containers.containers.executor) environment;
    in
    {
      checks = lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
        homelab-yt-studio =
          assert nginx.forceSSL;
          assert lib.hasInfix config.homelab.privateClientsOnly location.extraConfig;
          assert location.proxyPass == "http://unix:${socket}";
          assert (environment.EXECUTOR_APPS_ALLOW_PRIVATE_FETCH or "false") == "false";
          assert builtins.fromJSON environment.EXECUTOR_URL_ALLOW_HTTP_ORIGINS == [ "https://${host}" ];
          pkgs.runCommand "homelab-yt-studio" { } ''
            timeout 90 ${python pkgs}/bin/python ${./.}/smoke.py ${lib.getExe (studio pkgs)} ${serve}
            touch "$out"
          '';
      };
    };
}
