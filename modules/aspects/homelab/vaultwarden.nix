_: {
  flake.modules.nixos.homelab-vaultwarden = {
    services.vaultwarden = {
      enable = true;
      domain = "vault.haahr.me";
      configureNginx = true;
      backupDir = "/var/backup/vaultwarden";
      config.SIGNUPS_ALLOWED = false;
    };
  };
}
