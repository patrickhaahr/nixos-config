{ self, inputs, ... }:
{
  flake.modules.nixos.lili-hardware = {
    imports =
      (with inputs.nixos-raspberrypi.nixosModules; [
        raspberry-pi-5.base
        raspberry-pi-5.bluetooth
        sd-image
      ])
      ++ [ self.modules.nixos.data-disks ];

    dataDisks = {
      partitions.hdd = {
        mountPoint = "/mnt/hdd";
        fsType = "ext4";
        owner = "ph";
      };
      state = {
        forgejo = {
          disk = "hdd";
          units = [
            "forgejo"
            "forgejo-secrets"
          ];
        };
        immich = {
          disk = "hdd";
          units = [ "immich-server" ];
        };
        openhome = {
          disk = "hdd";
          units = [
            "openhome-api"
            "openhome-mcp"
            "openhome-dashboard"
          ];
        };
        qbittorrent = {
          disk = "hdd";
          path = "/var/lib/qBittorrent";
        };
        postgresql = {
          disk = "hdd";
          units = [
            "postgresql"
            "postgresql-setup"
          ];
        };
        postgresql-backup = {
          disk = "hdd";
          path = "/var/backup/postgresql";
          units = [ "postgresqlBackup-immich" ];
        };
        redis-immich.disk = "hdd";
      };
    };
    users.users.git.uid = 900;
    users.groups.git.gid = 900;
  };
}
