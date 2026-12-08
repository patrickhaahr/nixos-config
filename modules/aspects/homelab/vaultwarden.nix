{ self, ... }:
{
  flake.modules.nixos.homelab-vaultwarden =
    { config, ... }:
    {
      imports = [ self.modules.nixos.homelab-backup-client ];

      services.vaultwarden = {
        enable = true;
        domain = "vault.haahr.me";
        configureNginx = true;
        backupDir = "/var/backup/vaultwarden";
        config.SIGNUPS_ALLOWED = false;
      };

      homelab.backup.paths = [ config.services.vaultwarden.backupDir ];
    };
}
