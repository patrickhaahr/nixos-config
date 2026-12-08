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
      firewall = config.networking.firewall;
      failures =
        lib.optional (lib.any (published: !lib.hasPrefix "127.0.0.1:" published)
          config.virtualisation.oci-containers.containers.excalidraw.ports
        ) "excalidraw is published beyond 127.0.0.1"
        ++ lib.optional (
          lib.elem port firewall.allowedTCPPorts
          || lib.any (iface: lib.elem port iface.allowedTCPPorts) (lib.attrValues firewall.interfaces)
        ) "excalidraw's port ${toString port} is open in the firewall"
        ++ lib.optional (
          config.services.nginx.virtualHosts."draw.${config.homelab.domain}".locations."/".extraConfig
          != config.homelab.privateClientsOnly
        ) "excalidraw admits more than private clients";
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        homelab-excalidraw-wiring =
          if failures == [ ] then
            pkgs.runCommand "homelab-excalidraw-wiring" { } "touch $out"
          else
            throw "homelab-excalidraw-wiring failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
