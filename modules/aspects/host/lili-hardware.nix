{ self, inputs, ... }:
{
  flake.modules.nixos.lili-hardware = {
    imports =
      (with inputs.nixos-raspberrypi.nixosModules; [
        raspberry-pi-5.base
        raspberry-pi-5.bluetooth
        sd-image
      ])
      ++ (with self.modules.nixos; [
        data-disks
        homelab-backup-client
      ]);

    boot.supportedFilesystems.zfs = false;

    services.udev.extraRules = ''
      ACTION=="add|change", SUBSYSTEM=="block", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/scheduler}="bfq"
    '';

    homelab.backup = {
      paths = [ "/mnt/hdd/private" ];
      healthcheck = true;
    };

    dataDisks = {
      partitions.hdd = {
        mountPoint = "/mnt/hdd";
        fsType = "ext4";
        owner = "ph";
      };
      state = {
        bazarr = {
          disk = "hdd";
          units = [
            "bazarr"
            "restic-backups-lili"
          ];
        };
        forgejo = {
          disk = "hdd";
          units = [
            "forgejo"
            "forgejo-secrets"
            "restic-backups-lili"
          ];
        };
        immich = {
          disk = "hdd";
          units = [
            "immich-server"
            "restic-backups-lili"
          ];
        };
        hjem = {
          disk = "hdd";
          units = [
            "hjem-api"
            "restic-backups-lili"
          ];
        };
        hjem-secrets = {
          disk = "hdd";
          units = [
            "hjem-secrets"
            "hjem-api"
            "hjem-mcp"
            "hjem-dashboard"
          ];
        };
        openhome = {
          disk = "hdd";
          units = [
            "openhome-api"
            "openhome-mcp"
            "openhome-dashboard"
            "restic-backups-lili"
          ];
        };
        openhome-integrations = {
          disk = "hdd";
          units = [ "openhome-api" ];
        };
        qbittorrent = {
          disk = "hdd";
          path = "/var/lib/qBittorrent";
          units = [
            "qbittorrent"
            "restic-backups-lili"
          ];
        };
        prowlarr = {
          disk = "hdd";
          units = [
            "prowlarr"
            "restic-backups-lili"
          ];
        };
        radarr = {
          disk = "hdd";
          units = [
            "radarr"
            "restic-backups-lili"
          ];
        };
        seerr = {
          disk = "hdd";
          units = [
            "seerr"
            "restic-backups-lili"
          ];
        };
        sonarr = {
          disk = "hdd";
          units = [
            "sonarr"
            "restic-backups-lili"
          ];
        };
        sqlite-backup = {
          disk = "hdd";
          path = "/var/backup/sqlite";
          units = [ "restic-backups-lili" ];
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
          units = [
            "postgresqlBackup-immich"
            "restic-backups-lili"
          ];
        };
        redis-immich.disk = "hdd";
      };
    };
  };
}
