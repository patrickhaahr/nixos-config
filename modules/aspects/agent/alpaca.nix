{ self, inputs, ... }:
{
  perSystem =
    { lib, pkgs, ... }:
    let
      workspace = inputs.uv2nix.lib.workspace.loadWorkspace {
        workspaceRoot = pkgs.fetchFromGitHub {
          owner = "alpacahq";
          repo = "alpaca-mcp-server";
          tag = "v2.4.1";
          hash = "sha256-7SO1eD6u9hblaoZLv4aunPVlE3kXICiJqAFxI05lleg=";
        };
      };
      pythonSet =
        (pkgs.callPackage inputs.pyproject-nix.build.packages { python = pkgs.python3; }).overrideScope
          (
            lib.composeManyExtensions [
              inputs.pyproject-build-systems.overlays.wheel
              (workspace.mkPyprojectOverlay { sourcePreference = "wheel"; })
            ]
          );
    in
    {
      packages.alpaca-mcp-server = pythonSet.mkVirtualEnv "alpaca-mcp-server" workspace.deps.default;
    };

  flake.modules.homeManager.alpaca =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      envFile = "${config.home.homeDirectory}/.config/alpaca/env";
    in
    {
      imports = [
        inputs.sops-nix.homeManagerModules.sops
        self.modules.homeManager.specialists
      ];

      sops = {
        age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
        secrets.alpaca_env = {
          sopsFile = ../../../secrets/hermes/env.yaml;
          path = envFile;
        };
      };

      agents.specialists.alpaca = {
        displayName = "Alpaca";
        harnesses = [ "antigravity" ];
        domain = "Paper trading, positions and market data on Alpaca.";
        mcpServers.alpaca = {
          command =
            lib.getExe' self.packages.${pkgs.stdenv.hostPlatform.system}.alpaca-mcp-server
              "alpaca-mcp-server";
          args = [
            "--env-file"
            envFile
          ];
          env.ALPACA_PAPER_TRADE = "true";
        };
      };
    };
}
