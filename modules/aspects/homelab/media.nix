{ self, ... }:
{
  flake.modules.nixos.homelab-media =
    { config, lib, ... }:
    let
      cfg = config.homelab.media;
    in
    {
      key = "homelab-media";

      options.homelab.media = {
        host = lib.mkOption {
          type = lib.types.str;
          default = "pi";
          description = "MagicDNS name of the host that exports the media tree.";
        };

        exportPath = lib.mkOption {
          type = lib.types.path;
          default = "/mnt/hdd/media";
          description = "Media tree on the media host.";
        };

        mountPoint = lib.mkOption {
          type = lib.types.path;
          default = "/mnt/media";
          readOnly = true;
          description = "Where clients mount the export, and where Jellyfin binds its libraries from.";
        };

        sentinel = lib.mkOption {
          type = lib.types.path;
          default = "${cfg.mountPoint}/.media-online";
          readOnly = true;
          description = "File in the export's root that exists only while the HDD is mounted on the media host.";
        };
      };

      config.boot.kernelModules = [ "nfsv4" ];

      config.fileSystems.${cfg.mountPoint} = {
        device = "${cfg.host}:${cfg.exportPath}";
        fsType = "nfs4";
        options = [
          "nfsvers=4.2"
          "ro"
          "softerr"
          "timeo=50"
          "retrans=2"
          "retry=0"
          "nofail"
          "x-systemd.automount"
          "x-systemd.idle-timeout=60"
          "x-systemd.mount-timeout=35s"
          "x-systemd.after=tailscaled.service"
        ]
        ++ lib.optionals config.services.gvfs.enable [
          "x-gvfs-show"
          "x-gvfs-name=Media"
        ];
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      clients = lib.filterAttrs (
        _: host: host.config ? homelab && host.config.homelab ? media
      ) self.nixosConfigurations;

      problems =
        host: hostConfig:
        let
          mount = hostConfig.fileSystems.${hostConfig.homelab.media.mountPoint};
          lacks = option: !(lib.elem option mount.options);
        in
        lib.optional (lacks "ro") "${host}: media mount is not read-only"
        ++ lib.optional (lacks "nofail") "${host}: media mount is not nofail"
        ++ lib.optional (
          hostConfig.security.lockKernelModules && !(lib.elem "nfsv4" hostConfig.boot.kernelModules)
        ) "${host}: kernel modules lock before nfsv4 loads";

      failures = lib.concatLists (lib.mapAttrsToList (host: h: problems host h.config) clients);
    in
    {
      checks.homelab-media =
        if failures == [ ] then
          pkgs.runCommand "homelab-media" { } "touch $out"
        else
          throw "homelab-media check failed:\n${lib.concatStringsSep "\n" failures}";
    };
}
