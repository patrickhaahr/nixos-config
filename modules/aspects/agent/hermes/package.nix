{ inputs, ... }: {
  flake.modules.homeManager.agent-hermes =
    { pkgs, lib, ... }:
    {
      programs.hermes-agent.enable = true;
      programs.pandoc.enable = true;
      home.packages = [
        pkgs.python3
        pkgs.poppler-utils
        pkgs.qpdf
        pkgs.tesseract
        pkgs._7zz
        pkgs.libreoffice-fresh
      ];
      services.hermes-agent.package =
        inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.default.override
          (old: {
            version = "1.0.8";
            pyproject-build-systems.overlays.default =
              lib.composeExtensions old.pyproject-build-systems.overlays.default
                (
                  _: prev: {
                    resolveVirtualEnv =
                      spec: builtins.filter (dep: dep.pname or null != "browser-harness") (prev.resolveVirtualEnv spec);
                  }
                );
          });
    };
}
