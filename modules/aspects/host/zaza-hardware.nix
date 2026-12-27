{ self, ... }:
{
  flake.modules.nixos.zaza-hardware =
    {
      config,
      lib,
      pkgs,
      modulesPath,
      ...
    }:
    {
      imports = [
        (modulesPath + "/installer/scan/not-detected.nix")
        self.modules.nixos.data-disks
        self.modules.nixos.roblox-display
      ];
      dataDisks.partitions = {
        backup.mountPoint = "/mnt/backup";
        dev = {
          mountPoint = "${config.users.users.hermes.home}/dev";
          owner = "hermes";
          options = [ "compress=zstd" ];
        };
      };
      boot = {
        initrd = {
          availableKernelModules = [
            "xhci_pci"
            "ahci"
            "usbhid"
            "uas"
            "sd_mod"
          ];
          kernelModules = [ ];
          luks.devices."luks-4b887d46-af7b-4153-9105-3f9286df520d" = {
            device = "/dev/disk/by-uuid/4b887d46-af7b-4153-9105-3f9286df520d";
            crypttabExtraOpts = [ "tpm2-device=auto" ];
          };
        };
        loader = {
          systemd-boot.enable = true;
          efi.canTouchEfiVariables = true;
        };
        kernelPackages = pkgs.linuxPackages_7_3;
        kernelModules = [ "kvm-intel" ];
        extraModulePackages = [ ];
      };
      fileSystems = {
        "/" = {
          device = "/dev/mapper/luks-4b887d46-af7b-4153-9105-3f9286df520d";
          fsType = "ext4";
        };
        "/boot" = {
          device = "/dev/disk/by-uuid/6348-8E7C";
          fsType = "vfat";
          options = [
            "fmask=0077"
            "dmask=0077"
          ];
        };
      };
      swapDevices = [
        {
          device = lib.mkForce "/swapfile";
          label = "swapfile";
          size = 8192;
        }
      ];
      systemd.services = {
        systemd-vconsole-setup = {
          restartIfChanged = false;
          serviceConfig.TimeoutStartSec = 30;
        };
        reload-systemd-vconsole-setup.enable = false;
      };
      roblox-display.gpu = "0000:01:00.0";
      home-manager.users.hermes.systemd.user.services.roblox-studio.Service = {
        MemoryHigh = "7G";
        MemoryMax = "8G";
      };
      networking.interfaces.enp2s0.wakeOnLan = {
        enable = true;
        policy = [ "magic" ];
      };
      nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
      hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
    };
}
