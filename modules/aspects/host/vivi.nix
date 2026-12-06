{ self, inputs, ... }:
{
  flake.nixosConfigurations.vivi = inputs.nixos-raspberrypi.lib.nixosSystem {
    modules = [ self.modules.nixos.vivi ];
  };

  flake.modules.nixos.vivi =
    { config, ... }:
    {
      imports = with self.modules.nixos; [
        vivi-hardware
        binary-cache
        homelab-backup-client
        homelab-dns-over-https
        homelab-proxy
        homelab-vaultwarden
        identity-ph-vivi
        nix-features
        openssh
        tailscale
      ];

      networking = {
        hostName = "vivi";
        useDHCP = true;
      };

      services.avahi = {
        enable = true;
        publish = {
          enable = true;
          addresses = true;
        };
      };

      homelab.backup.paths = [ config.services.vaultwarden.backupDir ];

      system.stateVersion = "26.05";
    };
}
