{ self, inputs, ... }:
let
  openhomeModule =
    {
      lib,
      pkgs,
      config,
      ...
    }:
    let
      cfg = config.programs.openhome;
      openhomePackage = inputs.openhome.packages.${pkgs.stdenv.hostPlatform.system}.openhome;
      openhome = lib.getExe' openhomePackage "openhome";
      mkOpenhomeIrRetryScript =
        command:
        pkgs.writeShellScript "openhome-ir-${command}-retry" ''
          for _ in $(seq 1 30); do
            if ${openhome} ir edifier ${lib.escapeShellArg command} >/dev/null; then
              exit 0
            fi

            sleep 1
          done

          exit 1
        '';
      automationUser = "openhome";
      automationServiceConfig = {
        Type = "oneshot";
        User = automationUser;
        Environment = "OPENHOME_API_KEY_FILE=${config.sops.secrets.openhome_api_key.path}";
      };
    in
    {
      imports = [
        self.modules.nixos.desktop-session
        self.modules.nixos.sops
      ];

      options.programs.openhome = {
        enable = lib.mkEnableOption "OpenHome integration";

        automations.enable = lib.mkEnableOption "speaker boot and shutdown automations";
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ openhomePackage ];

        desktop.binds = lib.mapAttrs (_: args: { command = [ openhome ] ++ args; }) {
          "Super+M" = [
            "ir"
            "edifier"
            "mute"
          ];
          "Super+Left" = [
            "ir"
            "edifier"
            "bluetooth"
          ];
          "Super+Right" = [
            "ir"
            "edifier"
            "optical"
          ];
          "Super+Up" = [
            "ir"
            "edifier"
            "volume-up"
          ];
          "Super+Down" = [
            "ir"
            "edifier"
            "volume-down"
          ];
          "Super+T" = [
            "ir"
            "lgtv"
            "power"
          ];
          "Super+Shift+Up" = [
            "lights"
            "on"
          ];
          "Super+Shift+Down" = [
            "lights"
            "off"
          ];
        };

        sops.secrets = lib.mkIf cfg.automations.enable {
          openhome_api_key.owner = automationUser;
        };

        users = lib.mkIf cfg.automations.enable {
          users.${automationUser} = {
            isSystemUser = true;
            group = automationUser;
          };
          groups.${automationUser} = { };
        };

        systemd.services = lib.mkIf cfg.automations.enable {
          openhome-bluetooth-at-boot = {
            description = "Send OpenHome bluetooth request at boot";
            wantedBy = [ "multi-user.target" ];
            wants = [ "network-online.target" ];
            after = [ "network-online.target" ];
            serviceConfig = automationServiceConfig // {
              ExecStart = mkOpenhomeIrRetryScript "bluetooth";
              TimeoutStartSec = 35;
            };
          };

          openhome-optical-at-shutdown = {
            description = "Send OpenHome optical request at shutdown";

            wantedBy = [ "multi-user.target" ];
            after = [
              "network.target"
              "tailscaled.service"
            ];
            conflicts = [ "shutdown.target" ];
            before = [ "shutdown.target" ];
            unitConfig.DefaultDependencies = false;
            serviceConfig = automationServiceConfig // {
              RemainAfterExit = true;
              ExecStart = "${pkgs.coreutils}/bin/true";
              ExecStop = mkOpenhomeIrRetryScript "optical";
              TimeoutStopSec = 35;
            };
          };
        };
      };
    };
in
{
  flake.modules.homeManager.openhome =
    { config, ... }:
    {
      imports = [ inputs.sops-nix.homeManagerModules.sops ];

      sops = {
        defaultSopsFile = ./../../../secrets/nika.yaml;
        age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
        secrets.openhome_api_key.path = ".config/openhome/api-key";
      };
    };

  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    let
      openhomeEval = inputs.nixpkgs.lib.nixosSystem {
        modules = [
          inputs.nixpkgs.nixosModules.readOnlyPkgs
          openhomeModule
          {
            nixpkgs.pkgs = pkgs;
            programs.openhome.enable = true;
            programs.openhome.automations.enable = true;
            networking.hostName = "nika";
            system.stateVersion = "25.11";
          }
        ];
      };
      bluetoothBootService = openhomeEval.config.systemd.services.openhome-bluetooth-at-boot;
      opticalShutdownService = openhomeEval.config.systemd.services.openhome-optical-at-shutdown;
      openhomeCli = builtins.head openhomeEval.config.environment.systemPackages;
      nika = self.nixosConfigurations.nika.config;
      phSops = nika.home-manager.users.ph.sops;
      zaza = self.nixosConfigurations.zaza.config;
      zazaHermes = zaza.home-manager.users.hermes;
      hermesSops = zazaHermes.sops;
      hermesSkillsDir = zazaHermes.home.file.".agents/skills".source;
      openhomeSkill = inputs.openhome + "/skills/openhome/SKILL.md";
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        openhome-cli-package = pkgs.runCommand "openhome-cli-package" { } ''
          test '${openhomeCli}' = '${inputs.openhome.packages.${system}.openhome}'
          test -x '${openhomeCli}/bin/openhome'

          touch "$out"
        '';

        openhome-bluetooth-boot-wiring = pkgs.runCommand "openhome-bluetooth-boot-wiring" { } ''
          test '${builtins.toJSON bluetoothBootService.wantedBy}' = '["multi-user.target"]'
          test '${builtins.toJSON bluetoothBootService.wants}' = '["network-online.target"]'
          test '${builtins.toJSON bluetoothBootService.after}' = '["network-online.target"]'
          test '${builtins.toJSON bluetoothBootService.serviceConfig.TimeoutStartSec}' = '35'
          grep -F 'openhome ir edifier bluetooth' '${bluetoothBootService.serviceConfig.ExecStart}'
          grep -F 'seq 1 30' '${bluetoothBootService.serviceConfig.ExecStart}'
          grep -F 'sleep 1' '${bluetoothBootService.serviceConfig.ExecStart}'

          touch "$out"
        '';

        openhome-optical-shutdown-wiring = pkgs.runCommand "openhome-optical-shutdown-wiring" { } ''
          test '${builtins.toJSON opticalShutdownService.wantedBy}' = '["multi-user.target"]'
          test '${builtins.toJSON opticalShutdownService.after}' = '["network.target","tailscaled.service"]'
          test '${builtins.toJSON opticalShutdownService.conflicts}' = '["shutdown.target"]'
          test '${builtins.toJSON opticalShutdownService.before}' = '["shutdown.target"]'
          test '${builtins.toJSON opticalShutdownService.unitConfig.DefaultDependencies}' = 'false'
          test '${builtins.toJSON opticalShutdownService.serviceConfig.RemainAfterExit}' = 'true'
          test '${builtins.toJSON opticalShutdownService.serviceConfig.TimeoutStopSec}' = '35'
          test '${builtins.toJSON opticalShutdownService.serviceConfig.User}' = '"openhome"'
          test '${builtins.toJSON opticalShutdownService.serviceConfig.Environment}' = '"OPENHOME_API_KEY_FILE=/run/secrets/openhome_api_key"'
          grep -F 'openhome ir edifier optical' '${opticalShutdownService.serviceConfig.ExecStop}'
          grep -F 'seq 1 30' '${opticalShutdownService.serviceConfig.ExecStop}'

          touch "$out"
        '';

        openhome-nika-wiring = pkgs.runCommand "openhome-nika-wiring" { } ''
          # Nika installs the pinned OpenHome CLI package.
          test 'true' = '${
            builtins.toJSON (
              builtins.elem inputs.openhome.packages.${system}.openhome nika.environment.systemPackages
            )
          }'

          # Nika renders the API Key as a user-owned key file via SOPS. These
          # assertions inspect configuration only; the key value is never
          # decrypted, read, or printed here.
          test 'true' = '${builtins.toJSON nika.programs.openhome.enable}'
          # The speaker lifecycle automations must stay wired on nika.
          test 'true' = '${builtins.toJSON nika.programs.openhome.automations.enable}'
          test 'true' = '${builtins.toJSON (nika.systemd.services ? "openhome-bluetooth-at-boot")}'
          test 'true' = '${builtins.toJSON (nika.systemd.services ? "openhome-optical-at-shutdown")}'
          test '.config/openhome/api-key' = '${toString phSops.secrets.openhome_api_key.path}'
          case '${phSops.defaultSopsFile}' in
            *-nika.yaml) ;;
            *)
              exit 1
              ;;
          esac
          test '/home/ph/.config/sops/age/keys.txt' = '${phSops.age.keyFile}'

          touch "$out"
        '';

        openhome-zaza-wiring = pkgs.runCommand "openhome-zaza-wiring" { } ''
          # Zaza installs the pinned OpenHome CLI package without the Nika-only
          # speaker lifecycle automations.
          test 'true' = '${
            builtins.toJSON (
              builtins.elem inputs.openhome.packages.${system}.openhome zaza.environment.systemPackages
            )
          }'
          test 'true' = '${builtins.toJSON zaza.programs.openhome.enable}'
          test 'false' = '${builtins.toJSON zaza.programs.openhome.automations.enable}'
          test 'true' = '${builtins.toJSON (!(zaza.systemd.services ? "openhome-bluetooth-at-boot"))}'
          test 'true' = '${builtins.toJSON (!(zaza.systemd.services ? "openhome-optical-at-shutdown"))}'

          test '.hermes/.env' = '${toString hermesSops.secrets.hermes_env.path}'
          test '${./../../../secrets/hermes/env.yaml}' = '${hermesSops.defaultSopsFile}'
          test '.config/openhome/api-key' = '${toString hermesSops.secrets.openhome_api_key.path}'

          test -d '${hermesSkillsDir}/openhome'
          test -f '${hermesSkillsDir}/openhome/SKILL.md'

          # Only device controls need a terminal; MCP guidance stays available without one.
          ${pkgs.python3.withPackages (ps: [ ps.pyyaml ])}/bin/python3 - <<'PYEOF'
          import yaml

          text = open("${openhomeSkill}").read()
          fence = "---\n"
          assert text.startswith(fence), "missing frontmatter fence"
          end = text.index(fence, len(fence))
          frontmatter = yaml.safe_load(text[len(fence):end])
          hermes = frontmatter["metadata"]["hermes"]

          assert frontmatter["name"] == "openhome"
          assert "openhome" in frontmatter["description"].lower()
          assert "requires_toolsets" not in hermes
          assert hermes["category"] and hermes["tags"]

          body = text[end + len(fence):]
          assert "The CLI requires terminal access." in body
          for topic, tool in [("Reading", "reading_library"), ("Watchlists", "watchlist_entries")]:
              section = body.split(f"## {topic} with OpenHome MCP\n", 1)[1].split("\n## ", 1)[0]
              assert f"`{tool}`" in section, f"missing {tool} in {topic} MCP guidance"
          PYEOF
          grep -F 'openhome --help' '${openhomeSkill}'
          grep -F 'openhome health' '${openhomeSkill}'
          grep -F 'openhome lights on' '${openhomeSkill}'
          grep -F 'openhome lights off' '${openhomeSkill}'
          grep -F 'openhome ir status' '${openhomeSkill}'
          grep -F 'openhome ir edifier' '${openhomeSkill}'
          grep -F 'openhome ir lgtv' '${openhomeSkill}'
          grep -F 'openhome adguard status' '${openhomeSkill}'
          grep -F 'openhome adguard enable' '${openhomeSkill}'
          grep -F 'openhome adguard disable' '${openhomeSkill}'
          grep -F 'openhome adguard pause' '${openhomeSkill}'
          grep -F 'raw HTTP' '${openhomeSkill}'

          touch "$out"
        '';
      };
    };

  flake.modules.nixos.openhome = openhomeModule;
}
