{ self, inputs, ... }: {
  flake.nixosConfigurations.zaza = inputs.nixpkgs.lib.nixosSystem {
    modules = [ self.modules.nixos.zaza ];
  };

  flake.modules.nixos.zaza = {
    imports = [
      self.modules.nixos.zaza-hardware
      self.modules.nixos.locale-dk
      self.modules.nixos.doas
      self.modules.nixos.nix-features
      self.modules.nixos.nix-ld
      self.modules.nixos.android-emulator
      self.modules.nixos.bloodshot
      self.modules.nixos.home-manager
      self.modules.nixos.homelab-alerting
      self.modules.nixos.homelab-backup-server
      self.modules.nixos.homelab-executor
      self.modules.nixos.homelab-firecrawl
      self.modules.nixos.homelab-grafana
      self.modules.nixos.homelab-immich-machine-learning
      self.modules.nixos.homelab-jellyfin
      self.modules.nixos.homelab-librespeed
      self.modules.nixos.homelab-postiz
      self.modules.nixos.homelab-prometheus
      self.modules.nixos.homelab-searxng
      self.modules.nixos.homelab-seerr-signal
      self.modules.nixos.homelab-yt-studio
      self.modules.nixos.homelab-proxy
      self.modules.nixos.identity-ph-headless
      self.modules.nixos.agent-hermes-host
      self.modules.nixos.hermes-desktop
      self.modules.nixos.openhome
      self.modules.nixos.homelab-openhome-power
      self.modules.nixos.nvidia
      self.modules.nixos.roblox-headless
      self.modules.nixos.zaza-maintenance
      self.modules.nixos.binary-cache-server
      self.modules.nixos.canary
      self.modules.nixos.openssh
      self.modules.nixos.sops
      self.modules.nixos.nix-github-token
      self.modules.nixos.tailscale
      self.modules.nixos.t3code-service
    ];

    networking = {
      hostName = "zaza";
      networkmanager.enable = true;
    };
    users.users.ph.openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA9QHax4U5wGvtHs+J12lX6VwSfRAboJCAXVuUiNnM0+ nika-to-zaza"
    ];
    users.users.ph.extraGroups = [ "networkmanager" ];

    programs.openhome.enable = true;

    canary = {
      user = "hermes";
      sopsFile = ../../../secrets/zaza.yaml;
    };
    system.stateVersion = "25.11";
  };
}
