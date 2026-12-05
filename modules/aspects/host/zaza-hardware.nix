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
    let
      dataDisks = {
        backup = "zaza-backup";
        dev = "zaza-dev";
      };
      dataMounts = lib.mapAttrs' (
        name: _:
        lib.nameValuePair "/mnt/${name}" {
          device = "/dev/mapper/${name}";
          fsType = "btrfs";
          options = [
            "noatime"
            "nofail"
            "x-systemd.device-timeout=15s"
          ]
          ++ lib.optional (name == "dev") "compress=zstd";
        }
      ) dataDisks;
    in
    {
      imports = [
        (modulesPath + "/installer/scan/not-detected.nix")
        self.modules.nixos.sops
      ];
      sops.secrets = lib.mapAttrs' (name: _: lib.nameValuePair "${name}_disk_key" { }) dataDisks;
      environment.etc.crypttab.text = lib.concatLines (
        lib.mapAttrsToList (
          name: partlabel:
          "${name} /dev/disk/by-partlabel/${partlabel} ${
            config.sops.secrets."${name}_disk_key".path
          } luks,nofail,tries=1,x-systemd.device-timeout=15s"
        ) dataDisks
      );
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
        kernelPackages = pkgs.linuxPackages_latest;
        kernelModules = [ "kvm-intel" ];
        extraModulePackages = [ ];
      };
      fileSystems = dataMounts // {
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
      systemd.services.systemd-vconsole-setup.restartIfChanged = false;
      networking.interfaces.enp2s0.wakeOnLan = {
        enable = true;
        policy = [ "magic" ];
      };
      nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
      hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
    };
}
