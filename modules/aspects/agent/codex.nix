{ self, inputs, ... }:
{
  flake.modules.homeManager.codex =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      portableSettings = {
        approval_policy = "never";
        sandbox_mode = "danger-full-access";
        agents.max_concurrent_threads_per_session = 20;
        analytics.enabled = false;
        feedback.enabled = false;
        skills.config =
          map
            (name: {
              inherit name;
              enabled = false;
            })
            [
              "openai-docs"
              "pages:maintain-space"
              "pages:manage-schedules"
              "pages:organize-space"
              "pages:page-comments"
              "pages:write-page"
              "sites:sites"
              "sites:sites-remix"
              "visualize:visualize"
              "skill-creator"
              "skill-installer"
            ];
        plugins =
          lib.genAttrs
            [
              "documents@openai-primary-runtime"
              "pdf@openai-primary-runtime"
              "pages@openai-curated-remote"
              "sites@openai-curated-remote"
              "visualize@openai-bundled"
              "visualize@openai-curated-remote"
              "spreadsheets@openai-primary-runtime"
              "presentations@openai-primary-runtime"
              "template-creator@openai-primary-runtime"
            ]
            (_: {
              enabled = false;
            });
      };
      managedSettings = pkgs.writeText "codex-managed-settings.json" (
        builtins.toJSON (
          portableSettings
          // {
            mcp_servers = lib.mapAttrs (_: server: {
              inherit (server) command args env;
            }) config.agents.mcpServers;
          }
        )
      );
      mergeToml =
        pkgs.writers.writePython3 "codex-merge-settings"
          {
            libraries = [ pkgs.python3Packages.tomlkit ];
          }
          ''
            import json
            import pathlib
            import sys

            import tomlkit

            target = pathlib.Path(sys.argv[1])
            managed = json.loads(pathlib.Path(sys.argv[2]).read_text())
            doc = tomlkit.document()
            if target.exists():
                doc = tomlkit.parse(target.read_text())


            def merge(into, values):
                for key, value in values.items():
                    if isinstance(value, dict) and isinstance(into.get(key), dict):
                        merge(into[key], value)
                    else:
                        into[key] = value


            disabled = managed["skills"]["config"]
            names = {entry["name"] for entry in disabled}
            existing = doc.get("skills", {}).get("config", [])
            managed["skills"]["config"] = [
                entry for entry in existing if entry.get("name") not in names
            ] + disabled
            merge(doc, managed)
            rendered = tomlkit.dumps(doc)
            if not target.exists() or rendered != target.read_text():
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(rendered)
          '';
    in
    {
      key = "codex";

      imports = [
        self.modules.homeManager.agent-mcp
        self.modules.homeManager.agent-skills
      ];

      lib.agents.codex = {
        portableSettings = pkgs.writeText "codex-portable-settings.json" (builtins.toJSON portableSettings);
        inherit mergeToml;
      };

      home = {

        packages = [
          inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex
        ];

        file.".codex/AGENTS.md".source = config.lib.agents.instructions;
        activation.codexManagedSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          run ${mergeToml} ${config.home.homeDirectory}/.codex/config.toml ${managedSettings}
        '';
      };
    };
}
