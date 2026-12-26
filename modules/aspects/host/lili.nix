{ self, inputs, ... }:
{
  flake.nixosConfigurations.lili = inputs.nixos-raspberrypi.lib.nixosSystem {
    modules = [ self.modules.nixos.lili ];
  };

  flake.modules.nixos.lili = {
    imports = with self.modules.nixos; [
      lili-hardware
      lili-latest-packages
      binary-cache
      homelab-bazarr
      homelab-excalidraw
      homelab-forgejo
      homelab-hjem
      homelab-homepage
      homelab-immich
      homelab-media-host
      homelab-node-exporter
      homelab-openhome
      homelab-openhome-power
      homelab-prowlarr
      homelab-proxy
      homelab-qbittorrent
      homelab-radarr
      homelab-seerr
      homelab-sonarr
      identity-hermes-unprivileged
      identity-ph-lili
      nix-features
      openssh
      sops
      tailscale
      tailscale-no-subnet-routes
    ];

    hardware.bluetooth.settings.General.Privacy = "device";

    networking = {
      hostName = "lili";
      useDHCP = true;
    };

    system.stateVersion = "26.05";
  };
}
