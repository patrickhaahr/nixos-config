{ self, inputs, ... }: {
  flake.modules.nixos.hermes-desktop =
    { pkgs, lib, ... }:
    let
      ardia = inputs.ardia.packages.${pkgs.stdenv.hostPlatform.system}.default;
      ready = pkgs.writeShellScript "hermes-display-ready" ''
        set -eu
        printf 'WAYLAND_DISPLAY=%s\nSWAYSOCK=%s\n' "$WAYLAND_DISPLAY" "$SWAYSOCK" > "$XDG_RUNTIME_DIR/hermes-display/session"
        ${pkgs.systemd}/bin/systemd-notify --ready
      '';
      swayConfig = pkgs.writeText "hermes-sway.conf" ''
        output HEADLESS-1 mode 1920x1080
        xwayland disable
        default_border none
        exec ${ready}
      '';
      session = pkgs.writeShellApplication {
        name = "hermes-session";
        runtimeInputs = [ pkgs.systemd ];
        text = ''
          systemctl --user start hermes-display.service
          while IFS='=' read -r name value; do
            export "$name=$value"
          done < "$XDG_RUNTIME_DIR/hermes-display/session"
          exec "$@"
        '';
      };
    in
    {
      imports = [ self.modules.nixos.ardia ];
      home-manager.users.hermes = {
        home.packages = [
          session
          pkgs.sway-unwrapped
          pkgs.grim
        ];
        systemd.user.services = {
          hermes-display = {
            Unit.Description = "Headless Wayland display for Hermes";
            Service = {
              Type = "notify";
              NotifyAccess = "all";
              RuntimeDirectory = "hermes-display";
              Environment = [
                "WLR_BACKENDS=headless"
                "WLR_RENDERER=pixman"
                "WLR_LIBINPUT_NO_DEVICES=1"
              ];
              ExecStart = "${pkgs.sway-unwrapped}/bin/sway --unsupported-gpu -c ${swayConfig}";
              Restart = "always";
              RestartSec = 5;
              TimeoutStartSec = 20;
            };
            Install.WantedBy = [ "default.target" ];
          };
          ardia = {
            Unit = {
              Description = "Ardia on the Hermes display";
              BindsTo = [ "hermes-display.service" ];
              After = [ "hermes-display.service" ];
              PartOf = [ "hermes-display.service" ];
            };
            Service = {
              EnvironmentFile = "%t/hermes-display/session";
              ExecStart = lib.getExe ardia;
              Restart = "always";
              RestartSec = 5;
            };
            Install.WantedBy = [ "hermes-display.service" ];
          };
        };
      };
    };
}
