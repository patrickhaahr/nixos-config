{ inputs, self, ... }: {
  flake.modules.homeManager.agent-hermes =
    {
      config,
      osConfig,
      pkgs,
      lib,
      ...
    }:
    let

      politikdata.url = "https://mcp.politikdata.dk/mcp";
      openhome = {
        url = "https://openhome.haahr.me/mcp";
        headers.Authorization = "Bearer \${OPENHOME_API_KEY}";
      };

      profileDefaults = {
        model = {
          provider = "openai-codex";
          default = "gpt-6.3-astra";
        };
        approvals.mode = "off";
        terminal.backend = "local";
      };

      weakSettings = pkgs.writeText "hermes-weak.json" (
        builtins.toJSON (
          profileDefaults
          // {
            platform_toolsets = {
              signal = [
                "code_execution"
                "connections"
                "cronjob"
                "file"
                "memory"
                "terminal"
              ];
              cron = [ "memory" ];
            };
            agent.disabled_toolsets = [
              "delegation"
              "computer_use"
              "browser"
              "skills"
              "kanban"
              "a2a"
            ];
            mcp_servers = {
              inherit politikdata;
              itslearning = {
                url = "https://itslearning-kp-mcp.aloojhayat.workers.dev/mcp";
                enabled = true;
                timeout = 60;
                headers.Authorization = "Bearer \${MCP_ITSLEARNING_API_KEY}";
              };
            };
          }
        )
      );

      uwuSettings = pkgs.writeText "hermes-uwu.json" (
        builtins.toJSON (
          profileDefaults
          // {
            platform_toolsets.signal = [
              "web"
              "browser"
              "terminal"
              "file"
              "code_execution"
              "vision"
              "image_gen"
              "tts"
              "skills"
              "todo"
              "memory"
              "session_search"
              "connections"
              "clarify"
              "delegation"
              "cronjob"
              "computer_use"
            ];
            mcp_servers = { inherit openhome; };
          }
        )
      );

      seedSettings = pkgs.writeText "hermes-seed-settings.json" (
        builtins.toJSON {
          model = {
            provider = "openai-codex";
            default = "gpt-6.1-sol";
          };
          auxiliary.vision = {
            fallback_chain = [
              {
                provider = "opencode-go";
                model = "glm-5.3-flash";
              }
            ];
          };
          fallback_providers = [
            {
              provider = "opencode-go";
              model = "glm-5.3-flash";
            }
            {
              provider = "opencode-go";
              model = "gpt-6-luna";
            }
          ];
          moa = {
            default_preset = "default";
            presets = {
              default = {
                reference_models = [
                  {
                    provider = "opencode-go";
                    model = "deepseek-v4-flash";
                  }
                  {
                    provider = "opencode-go";
                    model = "glm-5.3-flash";
                  }
                  {
                    provider = "opencode-go";
                    model = "kimi-k2.5";
                  }
                ];
                aggregator = {
                  provider = "opencode-go";
                  model = "grok-4.6";
                };
                max_tokens = 4096;
                enabled = true;
              };
            };
          };
          agent = {
            max_turns = 90;
            disabled_toolsets = [ "browser" ];
            system_prompt = "For browser interaction, load the ardia skill and use ardia-cli through the terminal. Use agent-browser only as the skill's fallback.";
          };
          display.tool_progress = "all";

          skills.external_dirs = [ ];
          approvals.mode = "off";
          delegation = {
            subagent_auto_approve = true;
          };
          session_reset.mode = "none";
          wake_word.enabled = false;
          mcp_servers = { inherit openhome politikdata; };
        }
      );

      seedConfig = pkgs.writeScript "hermes-config-seed" ''
        #!${pkgs.python3.withPackages (ps: [ ps.ruamel-yaml ])}/bin/python3
        import json, sys
        from pathlib import Path
        from ruamel.yaml import YAML

        yaml = YAML(typ="safe", pure=True)
        yaml.version = (1, 1)
        yaml.default_flow_style = False
        yaml.sort_base_mapping_type_on_output = False

        seed = json.loads(Path(sys.argv[1]).read_text())
        config_path = Path(sys.argv[2])
        existing = (yaml.load(config_path) if config_path.exists() else None) or {}

        def seed_into(base, defaults):
            result = dict(base)
            for k, v in defaults.items():
                if k not in result:
                    result[k] = v
                elif isinstance(result[k], dict) and isinstance(v, dict):
                    result[k] = seed_into(result[k], v)
            return result

        merged = seed_into(existing, seed)
        if merged != existing:
            config_path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            yaml.dump(merged, config_path)
      '';

      patchConfig = pkgs.writeScript "hermes-config-patch" ''
        #!${pkgs.python3.withPackages (ps: [ ps.ruamel-yaml ])}/bin/python3
        import json, sys
        from uuid import UUID
        from pathlib import Path
        from ruamel.yaml import YAML

        yaml = YAML()
        yaml.preserve_quotes = True

        config_path, command, *args = sys.argv[1:]
        doc = yaml.load(Path(config_path)) or {}

        def weak_chat_id():
            pairing = Path(config_path).parent / "profiles/weak/platforms/pairing/signal-approved.json"
            try:
                approved = json.loads(pairing.read_text())
                if isinstance(approved, dict) and len(approved) == 1:
                    candidate = next(iter(approved))
                    if str(UUID(candidate)) == candidate:
                        return candidate
            except (OSError, ValueError):
                pass
            return "__WEAK_UID__"

        def set_route_chat_ids(assignments):
            routes = (doc.get("gateway") or {}).get("profile_routes") or []
            chat_ids = dict(a.split("=", 1) for a in assignments)
            chat_ids["signal-dm-weak"] = weak_chat_id()
            changed = False
            for route in routes:
                chat_id = chat_ids.get(route.get("name"))
                if chat_id is not None and route.get("chat_id") != chat_id:
                    route["chat_id"] = chat_id
                    changed = True
            return changed

        def enable_plugin(name):
            plugins = doc.get("plugins")
            if plugins is None:
                plugins = doc["plugins"] = {}
            if plugins.get("enabled") is None:
                plugins["enabled"] = []
            if name in plugins["enabled"]:
                return False
            plugins["enabled"].insert(0, name)
            return True

        commands = {
            "route-chat-ids": lambda: set_route_chat_ids(args),
            "enable-plugin": lambda: enable_plugin(*args),
        }
        if commands[command]():
            yaml.dump(doc, Path(config_path))
      '';
    in
    {
      imports = [
        inputs.hermes-agent.homeManagerModules.default
      ];

      home = {
        activation = {

          hermes-restart =
            lib.hm.dag.entryAfter
              [
                "reloadSystemd"
                "hermes-runtime-config"
                "hermes-signal-coach-route"
                "hermes-live-voice-plugin"
                "hermes-profile-openhome-key"
                "hermes-profile-signal-isolation"
              ]
              ''
                if [ -S "/run/user/$(id -u)/bus" ]; then
                  run env XDG_RUNTIME_DIR="/run/user/$(id -u)" \
                    ${pkgs.systemd}/bin/systemctl --user restart \
                    hermes-agent.service hermes-backend.service
                fi
              '';

          hermes-runtime-config = lib.hm.dag.entryAfter [ "hermesAgentSetup" ] ''
            hermes_home="${config.home.homeDirectory}/.hermes"
            run ${seedConfig} ${seedSettings} "$hermes_home/config.yaml"
            run ${seedConfig} ${weakSettings} "$hermes_home/profiles/weak/config.yaml"
            run ${seedConfig} ${uwuSettings} "$hermes_home/profiles/uwu/config.yaml"
            run install -m 0600 ${pkgs.writeText "hermes-unmanaged" "false"} "$hermes_home/.managed"
          '';

          hermes-signal-coach-route = lib.hm.dag.entryAfter [ "hermesAgentSetup" ] ''
            route_config="${config.home.homeDirectory}/.hermes/config.yaml"
            env_file="${config.home.homeDirectory}/.hermes/.env"
            route_chat_ids=()
            if [ -f "$env_file" ]; then
              group_id="$(grep '^SIGNAL_COACH_GROUP_ID=' "$env_file" | cut -d= -f2- | sed 's#^group:##' || true)"
              home_group_id="$(grep '^SIGNAL_HOME_GROUP_ID=' "$env_file" | cut -d= -f2- | sed 's#^group:##' || true)"
              homelab_group_id="$(grep '^SIGNAL_HOMELAB_GROUP_ID=' "$env_file" | cut -d= -f2- | sed 's#^group:##' || true)"
              home_channel="$(grep '^SIGNAL_HOME_CHANNEL=' "$env_file" | cut -d= -f2- || true)"
              uwu_user_id="$(grep '^SIGNAL_ALLOWED_USERS=' "$env_file" | cut -d= -f2- | tr ',' '\n' | grep -vxF "$home_channel" | grep . || true)"
              [ -z "$group_id" ] || route_chat_ids+=("signal-group-coach=group:$group_id")
              [ -z "$home_group_id" ] || route_chat_ids+=("signal-group-home=group:$home_group_id")
              [ -z "$homelab_group_id" ] || route_chat_ids+=("signal-group-homelab=group:$homelab_group_id")
              if [ -n "$uwu_user_id" ] && [ "$(printf '%s\n' "$uwu_user_id" | wc -l)" -eq 1 ]; then
                route_chat_ids+=("signal-dm-uwu=$uwu_user_id")
              fi
            fi
            if [ -f "$route_config" ]; then
              run ${patchConfig} "$route_config" route-chat-ids "''${route_chat_ids[@]}"
            fi
          '';

          hermes-live-voice-plugin = lib.hm.dag.entryAfter [ "hermes-runtime-config" ] ''
            for route_config in "${config.home.homeDirectory}/.hermes/config.yaml" "${config.home.homeDirectory}/.hermes"/profiles/*/config.yaml; do
              [ -f "$route_config" ] || continue
              run ${patchConfig} "$route_config" enable-plugin talk-desktop
            done
          '';

          hermes-profile-openhome-key = lib.hm.dag.entryAfter [ "hermes-runtime-config" ] ''
            key_file="${config.sops.secrets.openhome_api_key.path}"
            if [ -r "$key_file" ]; then
              for profile_config in "${config.home.homeDirectory}/.hermes"/profiles/*/config.yaml; do
                [ -f "$profile_config" ] || continue
                ${pkgs.gnugrep}/bin/grep -q 'OPENHOME_API_KEY' "$profile_config" || continue
                profile_env="$(dirname "$profile_config")/.env"
                tmp_env="$(mktemp "$profile_env.XXXXXX")"
                { [ -f "$profile_env" ] && ${pkgs.gnugrep}/bin/grep -v '^OPENHOME_API_KEY=' "$profile_env" || true
                  printf 'OPENHOME_API_KEY=%s\n' "$(cat "$key_file")"
                } > "$tmp_env"
                chmod 600 "$tmp_env"
                mv "$tmp_env" "$profile_env"
              done
            fi
          '';

          hermes-profile-signal-isolation = lib.hm.dag.entryAfter [ "hermesAgentSetup" ] ''
            for profile_env in "${config.home.homeDirectory}/.hermes"/profiles/*/.env; do
              [ -f "$profile_env" ] || continue
              ${pkgs.gnugrep}/bin/grep -qE '^SIGNAL_(HTTP_URL|ACCOUNT)=' "$profile_env" || continue
              tmp_env="$(mktemp "$profile_env.XXXXXX")"
              ${pkgs.gnugrep}/bin/grep -vE '^SIGNAL_(HTTP_URL|ACCOUNT)=' "$profile_env" > "$tmp_env" || true
              chmod 600 "$tmp_env"
              mv "$tmp_env" "$profile_env"
            done
          '';
        };
      };

      systemd.user.services = lib.genAttrs [ "hermes-agent" "hermes-backend" ] (_: {
        Service.Environment = lib.mkAfter [ "HERMES_MANAGED=false" ];
      });

      services.hermes-agent = {
        enable = true;
        gateway.enable = true;

        extraPythonPackages =
          let
            py = config.services.hermes-agent.package.python.pkgs;
            bare =
              p:
              p.overridePythonAttrs (
                old:
                let
                  deps = (old.dependencies or [ ]) ++ (old.propagatedBuildInputs or [ ]);
                  isPy = builtins.filter (d: d ? pythonModule) deps;
                  notPy = builtins.filter (d: !(d ? pythonModule)) deps;
                in
                {
                  dependencies = [ ];
                  propagatedBuildInputs = [ ];

                  nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ isPy;
                  buildInputs = (old.buildInputs or [ ]) ++ notPy;
                  doCheck = false;
                  dontCheckRuntimeDeps = true;
                  pythonImportsCheck = [ ];
                }
              );
          in
          map (name: bare py.${name}) [
            "aiortc"
            "aioice"
            "pyee"
            "pylibsrtp"
            "google-crc32c"
            "ifaddr"
            "dnspython"
            "pyopenssl"
          ];
        backend = {
          mode = "dashboard";
          host = "127.0.0.1";
          port = 9119;
        };

        settings = {

          gateway.profile_routes = [
            {
              name = "signal-group-coach";
              platform = "signal";

              chat_id = "group:__COACH_GID__";
              profile = "coach";
            }
            {
              name = "signal-group-home";
              platform = "signal";

              chat_id = "group:__HOME_GID__";
              profile = "household";
            }
            {
              name = "signal-group-homelab";
              platform = "signal";

              chat_id = "group:__HOMELAB_GID__";
              profile = "homelab";
            }
            {
              name = "signal-dm-uwu";
              platform = "signal";

              chat_id = "__UWU_UID__";
              profile = "uwu";
            }
            {
              name = "signal-dm-weak";
              platform = "signal";
              chat_id = "__WEAK_UID__";
              profile = "weak";
            }
          ];
          platforms.signal = {
            enabled = true;

            unauthorized_dm_behavior = "ignore";
          };

          dashboard.public_url = "https://hermes.${osConfig.homelab.domain}";
          dashboard.basic_auth = {
            username = "ph";
            password_hash = "scrypt$16384$8$1$M9G8Iaw1h0rCto5u539CDA==$Dig/ENDaIvTR2LUMb69z6FYkyV3WzS9iZKgtHQgx/B4=";
          };
        };
      };
    };
}
