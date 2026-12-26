_: {
  flake.modules.nixos.agent-hermes-dev-workspace =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      dev = config.dataDisks.partitions.dev.mountPoint;
    in
    {
      home-manager.users.hermes.xdg.configFile."direnv/lib/bun.sh".text = ''
        if [[ ! -v BUN_INSTALL_CACHE_DIR && $(pwd -P) == "${dev}/"* ]]; then
          export BUN_INSTALL_CACHE_DIR="${dev}/.cache/bun"
        fi
      '';

      systemd.services.hermes-workspace = {
        description = "Hermes dev workspace bootstrap";
        wantedBy = [ "multi-user.target" ];
        after = [
          "network-online.target"
          "sops-nix.service"
        ];
        wants = [ "network-online.target" ];

        serviceConfig = {
          Type = "oneshot";
          User = "hermes";
          Group = "users";
          ExecStart = pkgs.writeShellScript "hermes-workspace" ''
            export HOME=/home/hermes
            # ssh must be on PATH for git's transport lookup.
            export PATH=${pkgs.openssh}/bin:$PATH
            # ~/.config/gh/config.yml is an HM store symlink (read-only); keep
            # gh's mutable state (hosts.yml) where HM doesn't manage.
            export GH_CONFIG_DIR=$HOME/.local/share/gh

            token="$(sed -n 's/^GITHUB_TOKEN=//p' "$HOME/.hermes/.env")"
              if [ -n "$token" ]; then
                printf '%s\n' "$token" | ${lib.getExe pkgs.gh} auth login --with-token || true
              fi

              mkdir -p "$HOME/dev"
              if [ ! -d "$HOME/nixos-config/.git" ]; then
                ${lib.getExe pkgs.git} clone git@github.com:patrickhaahr/nixos-config "$HOME/nixos-config"
              fi
          '';
        };
      };
    };
}
