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
      };
    };
  };
}
