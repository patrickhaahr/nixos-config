{ self, inputs, ... }:
{
  flake.modules.nixos = {
    roblox-studio =
      { pkgs, lib, ... }:
      let
        mcpWine = ''
          wine_bin=$(grep -aom1 '/nix/store/[a-z0-9]\{32\}-wine64-[^/:]*/bin' ${lib.getExe pkgs.vinegar})
          vinegar="''${XDG_DATA_HOME:-$HOME/.local/share}/vinegar"
          export WINEPREFIX="''${XDG_STATE_HOME:-$HOME/.local/state}/roblox-studio-mcp"
          export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
          unset DISPLAY WAYLAND_DISPLAY
        '';
        studioMcp = pkgs.writeShellApplication {
          name = "roblox-studio-mcp";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.findutils
            pkgs.gnugrep
            pkgs.systemd
          ];
          text = ''
            systemctl --user start roblox-studio-mcp.service || true
            ${mcpWine}
            "$wine_bin/wine" cmd /c exit || systemctl --user restart roblox-studio-mcp.service
            newest=$(find "$vinegar/versions" -name StudioMCP.exe -printf '%T@ %p\n' | sort -n | tail -n1)
            exec "$wine_bin/wine" "''${newest#* }" "$@"
          '';
        };
      in
      {
        environment.systemPackages = [
          pkgs.vinegar
          studioMcp
        ];
        systemd.user.services.roblox-studio-mcp = {
          description = "Wine server for the Studio MCP servers of all agent chats";
          restartIfChanged = false;
          serviceConfig = {
            Type = "forking";
            StateDirectory = "roblox-studio-mcp";
          };
          script = ''
            ${mcpWine}
            "$wine_bin/wineserver" --persistent=60
          '';
          postStart = ''
            ${mcpWine}
            "$wine_bin/wine" cmd /c exit
            ln -sfnT "$vinegar/appdata/Roblox" "$WINEPREFIX/drive_c/users/$USER/AppData/Local/Roblox"
          '';
        };
      };

    roblox =
      {
        config,
        pkgs,
        lib,
        ...
      }:
      let
        display = config.roblox-display;
      in
      {
        imports = [ self.modules.nixos.roblox-display ];
        roblox-display = {
          environment = {
            ADW_DEBUG_COLOR_SCHEME = "prefer-dark";
            DRI_PRIME = "pci-${lib.replaceStrings [ ":" "." ] [ "_" "_" ] display.gpu}!";
            PIPEWIRE_REMOTE = "none";
            PULSE_SERVER = "none";
          };
          extraConfig = ''
            output HEADLESS-1 mode 3200x1800
            for_window [title="Roblox Studio$"] floating disable, border none
          '';
        };
        home-manager.users.${display.user}.systemd.user.services.roblox-studio.Service.Environment = [
          "DBUS_SESSION_BUS_ADDRESS=disabled:"
        ];
        services.flatpak.enable = true;
        systemd.services.flatpak-sober = {
          description = "Install or update the Sober Roblox player from Flathub";
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          path = [ pkgs.flatpak ];
          serviceConfig.Type = "oneshot";
          script = ''
            flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
            flatpak install --system --noninteractive --or-update flathub org.vinegarhq.Sober
          '';
        };
      };

    roblox-headless =
      {
        config,
        pkgs,
        lib,
        ...
      }:
      let
        hermes = config.home-manager.users.hermes;
        projectSettings = pkgs.writeText "roblox-t3-settings.json" (
          builtins.toJSON {
            projectSettingsOverrides."mcp:26dbed7c-8947-452a-bf24-533ebd0be5f2".mcpServers.roblox-studio = {
              enabled = true;
              transport = {
                type = "stdio";
                command = hermes.lib.roblox.session;
                args = [ "/run/current-system/sw/bin/roblox-studio-mcp" ];
                env = [ ];
              };
            };
          }
        );
      in
      {
        imports = [ self.modules.nixos.roblox-display ];
        roblox-display.user = "hermes";
        home-manager.users.hermes = {
          home.activation.robloxMcp = inputs.home-manager.lib.hm.dag.entryAfter [ "linkGeneration" ] ''
            run ${lib.getExe hermes.lib.agents.mergeJson} "$HOME/.t3/userdata/settings.json" ${projectSettings}
          '';
          systemd.user.services.roblox-display.Install.WantedBy = [ "default.target" ];
        };
      };

    roblox-display =
      {
        config,
        pkgs,
        lib,
        ...
      }:
      let
        cfg = config.roblox-display;
        ready = pkgs.writeShellScript "studio-display-ready" ''
          set -eu
          dir="$XDG_RUNTIME_DIR/roblox-display"
          printf 'DISPLAY=%s\nWAYLAND_DISPLAY=%s\nSWAYSOCK=%s\n' "$DISPLAY" "$WAYLAND_DISPLAY" "$SWAYSOCK" > "$dir/session"
          ${pkgs.systemd}/bin/systemd-notify --ready
        '';
        swayConfig = pkgs.writeText "studio-sway.conf" (
          ''
            output HEADLESS-1 mode 1920x1080
            xwayland force
            default_border none
            exec ${ready}
          ''
          + cfg.extraConfig
        );
        session = pkgs.writeShellApplication {
          name = "roblox-session";
          runtimeInputs = [ pkgs.systemd ];
          runtimeEnv = cfg.environment;
          text = ''
            systemctl --user start roblox-display.service
            while IFS='=' read -r name value; do
              export "$name=$value"
            done < "$XDG_RUNTIME_DIR/roblox-display/session"
            exec "$@"
          '';
        };
        releasePointer = pkgs.writeShellApplication {
          name = "roblox-release-pointer";
          runtimeInputs = [ pkgs.gnugrep ];
          text = ''
            wine_bin=$(grep -aom1 '/nix/store/[a-z0-9]\{32\}-wine64-[^/:]*/bin' ${lib.getExe pkgs.vinegar})
            export WINEPREFIX="''${XDG_DATA_HOME:-$HOME/.local/share}/vinegar/prefixes/studio"
            exec "$wine_bin/wine" reg add 'HKCU\Software\Wine\X11 Driver' /v GrabPointer /d N /f
          '';
        };
      in
      {
        key = "roblox-display";
        imports = [ self.modules.nixos.roblox-studio ];
        options.roblox-display = {
          user = lib.mkOption {
            type = lib.types.str;
            description = "User who runs Studio on the hidden display.";
          };
          gpu = lib.mkOption {
            type = lib.types.str;
            description = "PCI address of the graphics card that draws the hidden display.";
          };
          environment = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
            description = "Variables for every command that roblox-session runs.";
          };
          extraConfig = lib.mkOption {
            type = lib.types.lines;
            default = "";
            description = "Sway settings read after the shared ones.";
          };
        };
        config.home-manager.users.${cfg.user} = {
          lib.roblox.session = lib.getExe session;
          home.packages = [
            session
            pkgs.grim
          ];
          systemd.user.services = {
            roblox-studio = {
              Unit = {
                Description = "Roblox Studio on the headless display";
                Requires = [ "roblox-display.service" ];
                After = [ "roblox-display.service" ];
                PartOf = [ "roblox-display.service" ];
              };
              Service = {
                ExecStartPre = "-${lib.getExe session} ${lib.getExe releasePointer}";
                ExecStart = "${lib.getExe session} ${lib.getExe pkgs.vinegar} run studio";
                CPUQuota = "400%";
                Restart = "on-failure";
                RestartSec = 10;
              };
            };
            roblox-display = {
              Unit.Description = "Headless display for Roblox Studio";
              Service = {
                Type = "notify";
                NotifyAccess = "all";
                RuntimeDirectory = "roblox-display";
                Environment = [
                  "WLR_BACKENDS=headless"
                  "WLR_RENDERER=gles2"
                  "WLR_RENDER_DRM_DEVICE=/dev/dri/by-path/pci-${cfg.gpu}-render"
                  "PATH=${
                    lib.makeBinPath [
                      pkgs.xwayland
                      pkgs.bash
                    ]
                  }:/run/current-system/sw/bin"
                ];
                ExecStart = "${pkgs.sway-unwrapped}/bin/sway --unsupported-gpu -c ${swayConfig}";
                Restart = "on-failure";
                RestartSec = 5;
                TimeoutStartSec = 20;
              };
            };
          };
        };
      };
  };
}
