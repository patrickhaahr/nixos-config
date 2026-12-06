{ self, ... }:
let
  port = 8083;
  image = "docker.io/excalidraw/excalidraw:latest@sha256:f7ee194addd607bf831d2af0f0a34463dd4225e426cf35199ef0b12a803398e9";
in
{
  flake.modules.nixos.homelab-excalidraw =
    { config, ... }:
    {
      imports = [ self.modules.nixos.homelab-podman ];

      virtualisation.oci-containers.containers.excalidraw = {
        inherit image;
        ports = [ "127.0.0.1:${toString port}:80" ];
      };

      homelab.podmanNetworks.excalidraw = [ "excalidraw" ];

      services.nginx.virtualHosts."draw.${config.homelab.domain}".locations."/" = {
        proxyPass = "http://127.0.0.1:${toString port}";
        extraConfig = config.homelab.privateClientsOnly;
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      config = self.nixosConfigurations.lili.config;
      container = config.virtualisation.oci-containers.containers.excalidraw;
      unit = config.systemd.services.podman-excalidraw;
      vhost = config.services.nginx.virtualHosts."draw.lili.haahr.me";
      firewall = config.networking.firewall;
      portOpen =
        lib.elem port firewall.allowedTCPPorts
        || lib.any (iface: lib.elem port iface.allowedTCPPorts) (lib.attrValues firewall.interfaces);
      pinned = builtins.match ".+@sha256:[0-9a-f]{64}" container.image != null;
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        homelab-excalidraw-wiring = pkgs.runCommand "homelab-excalidraw-wiring" { } ''
          test 'true' = '${builtins.toJSON pinned}'
          test '["127.0.0.1:8083:80"]' = '${builtins.toJSON container.ports}'
          test 'true' = '${builtins.toJSON (lib.elem "podman-network-excalidraw.service" unit.requires)}'
          test 'true' = '${builtins.toJSON config.virtualisation.podman.enable}'
          test 'true' = '${builtins.toJSON config.virtualisation.podman.autoPrune.enable}'
          test 'false' = '${builtins.toJSON portOpen}'

          test 'lili.haahr.me' = '${vhost.useACMEHost}'
          test 'true' = '${builtins.toJSON vhost.forceSSL}'
          test 'http://127.0.0.1:8083' = '${vhost.locations."/".proxyPass}'
          grep -F 'allow 100.64.0.0/10;' <<<'${vhost.locations."/".extraConfig}'
          grep -F 'deny all;' <<<'${vhost.locations."/".extraConfig}'

          touch "$out"
        '';
      };
    };
}
