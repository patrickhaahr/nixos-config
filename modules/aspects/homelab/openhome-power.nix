_: {
  flake.modules.nixos.homelab-openhome-power =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      user = "openhome-power";
      keys = {
        nika = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOsuAt/Z7Zhk8egAFcUjUK+X2jDKrE2lYgjFEJUqgSSx openhome-power-nika";
        zaza = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAbsPP+Rxa/33adVt2wUBMA3oC68raz901a8dAtuj0s3 openhome-power-zaza";
      };
      systemd = config.systemd.package;
      cmd = "${systemd}/bin/systemd-run";
      args = action: [
        "--quiet"
        "--collect"
        "--on-active=3s"
        "--unit=openhome-power"
        "${systemd}/bin/systemctl"
        action
      ];
      request = action: "exec /run/wrappers/bin/doas -n ${cmd} ${lib.escapeShellArgs (args action)}";
      dispatch = pkgs.writeShellScript "openhome-power" ''
        case "''${SSH_ORIGINAL_COMMAND-}" in
          status) exec ${pkgs.coreutils}/bin/cat /proc/sys/kernel/random/boot_id ;;
          shutdown) ${request "poweroff"} ;;
          reboot) ${request "reboot"} ;;
          *) exit 64 ;;
        esac
      '';
    in
    {
      users.groups.${user} = { };
      users.users.${user} = {
        isSystemUser = true;
        group = user;
        shell = pkgs.bash;
        openssh.authorizedKeys.keys = [
          ''restrict,command="${dispatch}" ${keys.${config.networking.hostName}}''
        ];
      };
      services.openssh.settings.AllowUsers = [ user ];
      security.doas.extraRules =
        map
          (action: {
            inherit cmd;
            users = [ user ];
            runAs = "root";
            noPass = true;
            args = args action;
          })
          [
            "poweroff"
            "reboot"
          ];
    };
}
