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
      isLocal = config.networking.hostName == "lili";
      source = lib.optionalString isLocal ''from="127.0.0.1",'';
      keys = {
        lili = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILJm1+MksTSAEDQY/mf29HDvLA0w1C1yEGsS28pTVI8A openhome-power-lili";
        vivi = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMdRLjeL23fiSltr4Mn+XxOn5QDcQWgl1CrljgJDbbZu openhome-power-vivi";
        nika = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOsuAt/Z7Zhk8egAFcUjUK+X2jDKrE2lYgjFEJUqgSSx openhome-power-nika";
        zaza = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAbsPP+Rxa/33adVt2wUBMA3oC68raz901a8dAtuj0s3 openhome-power-zaza";
      };
      systemd = config.systemd.package;
      cmd = "${systemd}/bin/systemd-run";
      args = action: [
        "--quiet"
        "--collect"
        "--on-active=${if isLocal then "6s" else "3s"}"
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
          ''${source}restrict,command="${dispatch}" ${keys.${config.networking.hostName}}''
        ];
      };
      services.openssh.settings.AllowUsers = [ user ];
      security.doas.enable = true;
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
