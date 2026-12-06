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

    dataDisks.partitions.hdd = {
      mountPoint = "/mnt/hdd";
      fsType = "ext4";
      owner = "ph";
    };

    dataDisks.state.forgejo = {
      disk = "hdd";
      units = [
        "forgejo"
        "forgejo-secrets"
      ];
    };
    users.users.git.uid = 900;
    users.groups.git.gid = 900;
  };
}
