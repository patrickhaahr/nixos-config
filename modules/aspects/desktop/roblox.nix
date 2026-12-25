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

    roblox = { pkgs, ... }: {
      imports = [ self.modules.nixos.roblox-studio ];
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
        ready = pkgs.writeShellScript "studio-display-ready" ''
          set -eu
          dir="$XDG_RUNTIME_DIR/roblox-display"
          printf 'DISPLAY=%s\nWAYLAND_DISPLAY=%s\nSWAYSOCK=%s\n' "$DISPLAY" "$WAYLAND_DISPLAY" "$SWAYSOCK" > "$dir/session"
          ${pkgs.systemd}/bin/systemd-notify --ready
        '';
        swayConfig = pkgs.writeText "studio-sway.conf" ''
          output HEADLESS-1 mode 1920x1080
          xwayland force
          default_border none
          exec ${ready}
        '';
        hermes = config.home-manager.users.hermes;
        projectSettings = pkgs.writeText "roblox-t3-settings.json" (
          builtins.toJSON {
            projectSettingsOverrides."mcp:26dbed7c-8947-452a-bf24-533ebd0be5f2".mcpServers.roblox-studio = {
              enabled = true;
              transport = {
                type = "stdio";
                command = lib.getExe session;
                args = [ "/run/current-system/sw/bin/roblox-studio-mcp" ];
                env = [ ];
              };
            };
          }
        );
        session = pkgs.writeShellApplication {
          name = "roblox-session";
          runtimeInputs = [ pkgs.systemd ];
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
        imports = [ self.modules.nixos.roblox-studio ];
        home-manager.users.hermes = {
          home.packages = [
            session
            pkgs.grim
          ];
          home.activation.robloxMcp = inputs.home-manager.lib.hm.dag.entryAfter [ "linkGeneration" ] ''
            run ${lib.getExe hermes.lib.agents.mergeJson} "$HOME/.t3/userdata/settings.json" ${projectSettings}
          '';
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
                MemoryHigh = "7G";
                MemoryMax = "8G";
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
                  "WLR_RENDER_DRM_DEVICE=/dev/dri/by-path/pci-0000:01:00.0-render"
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
              Install.WantedBy = [ "default.target" ];
            };
          };
        };
      };
  };
}
