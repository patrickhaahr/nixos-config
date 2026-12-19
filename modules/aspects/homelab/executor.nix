{ self, ... }:
let
  port = 4400;
  image = "ghcr.io/usefulsoftwareco/executor-selfhost:beta@sha256:6c36f4663a1196bd2acc47b74a5a76f7ae0ddaa682d2dcd0ce2bd4cb167cd1e5";
in
{
  flake.modules.nixos.homelab-executor =
    { config, ... }:
    let
      origin = "https://executor.${config.homelab.domain}";
    in
    {
      imports = [ self.modules.nixos.homelab-podman ];

      virtualisation.oci-containers.containers.executor = {
        inherit image;
        ports = [ "127.0.0.1:${toString port}:${toString port}" ];
        volumes = [ "executor-data:/app/data" ];
        environment = {
          PORT = toString port;
          BETTER_AUTH_URL = origin;
        };
        extraOptions = [ "--init" ];
      };

      homelab.podmanNetworks.executor = [ "executor" ];

      services.nginx.virtualHosts."executor.${config.homelab.domain}".locations."/" = {
        proxyPass = "http://127.0.0.1:${toString port}";
        proxyWebsockets = true;
        extraConfig = ''
          ${config.homelab.privateClientsOnly}
          proxy_buffering off;
        '';
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      config = self.nixosConfigurations.zaza.config;
      firewall = config.networking.firewall;
      vhost = config.services.nginx.virtualHosts."executor.${config.homelab.domain}";
      failures =
        lib.optional (lib.any (published: !lib.hasPrefix "127.0.0.1:" published)
          config.virtualisation.oci-containers.containers.executor.ports
        ) "executor is published beyond 127.0.0.1"
        ++ lib.optional (
          lib.elem port firewall.allowedTCPPorts
          || lib.any (iface: lib.elem port iface.allowedTCPPorts) (lib.attrValues firewall.interfaces)
        ) "executor's port ${toString port} is open in the firewall"
        ++ lib.optional (
          !lib.hasInfix config.homelab.privateClientsOnly vhost.locations."/".extraConfig
        ) "executor admits more than private clients";
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        homelab-executor-wiring =
          if failures == [ ] then
            pkgs.runCommand "homelab-executor-wiring" { } "touch $out"
          else
            throw "homelab-executor-wiring failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
