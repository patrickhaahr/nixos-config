_: {
  perSystem =
    { lib, pkgs, ... }:
    let
      pnpm = pkgs.pnpm_12;
      packages = [
        {
          name = "e2e";
          version = "0.26.1";
        }
        {
          name = "@e2e-dev/web";
          version = "0.17.2";
        }
      ];
      workspaces = [ "@e2e-dev/core" ] ++ map (package: package.name) packages;
    in
    {
      packages.e2e = pkgs.stdenv.mkDerivation (finalAttrs: {
        pname = "e2e";
        inherit (lib.head packages) version;
        src = pkgs.fetchFromGitHub {
          owner = "e2e-inc";
          repo = "e2e";
          tag = "e2e@${finalAttrs.version}";
          hash = "sha256-Jk1O+h9173F9yCs5xgQY69UeO4grD51LyAZ4stOsiqQ=";
        };
        pnpmWorkspaces = workspaces;
        pnpmDeps = pkgs.fetchPnpmDeps {
          inherit (finalAttrs)
            pname
            version
            src
            pnpmWorkspaces
            ;
          inherit pnpm;
          fetcherVersion = 4;
          hash = "sha256-2B65pxHMbqhIpHIXoMjFfQN3OG9sPP7u0ZU7D6wwE64=";
        };
        nativeBuildInputs = [
          pkgs.nodejs_22
          pnpm
          pkgs.pnpmConfigHook
        ];
        buildPhase = ''
          runHook preBuild
          ${lib.concatMapStrings (workspace: "pnpm --filter ${workspace} run build\n") workspaces}
          runHook postBuild
        '';
        installPhase = ''
          runHook preInstall
          deploy() { pnpm --filter "$1" deploy --prod --offline --config.node-linker=hoisted "$2"; }
          deploy e2e $out/lib/node_modules/e2e
          deploy @e2e-dev/web $out/lib/node_modules/e2e/node_modules/@e2e-dev/web
          runHook postInstall
        '';
        passthru = { inherit packages; };
      });
    };
}
