_: {

  flake.modules.nixos.homelab-media =
    { config, lib, ... }:
    let
      cfg = config.homelab.media;
      modeOptions = {
        hard = [ "hard" ];
        automount = [
          "soft"
          "timeo=50"
          "retrans=2"
          "x-systemd.automount"
          "x-systemd.idle-timeout=60"
        ];
      };
    in
    {
      key = "homelab-media";

      options.homelab.media = {
        mode = lib.mkOption {
          type = lib.types.enum (lib.attrNames modeOptions);
          description = "hard keeps a stalled read blocked until the media host returns; automount mounts on first access and fails reads with an error once the media host stays silent.";
        };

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

      config.fileSystems.${cfg.mountPoint} = {
        device = "${cfg.host}:${cfg.exportPath}";
        fsType = "nfs4";
        options = [
          "nfsvers=4.2"
          "ro"
          "nofail"
          "_netdev"
          "x-systemd.mount-timeout=15s"
          "x-systemd.after=tailscaled.service"
        ]
        ++ modeOptions.${cfg.mode};
      };
    };
}
