{ inputs, ... }: {
  flake.modules.nixos.agent-hermes-host =
    { pkgs, ... }:
    let
      dns = pkgs.writeText "browser-dns" "nameserver 1.1.1.1\nnameserver 9.9.9.9\n";
    in
    {
      systemd.services.hermes-browser-proxy = {
        description = "Public web proxy for isolated Hermes browsers";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          User = "hermes";
          RuntimeDirectory = "hermes-browser-proxy";
          RuntimeDirectoryMode = "0700";
          UMask = "0077";
          IPAddressDeny = [
            "127.0.0.0/8"
            "169.254.0.0/16"
            "224.0.0.0/4"
            "0.0.0.0/8"
            "10.0.0.0/8"
            "100.64.0.0/10"
            "172.16.0.0/12"
            "192.168.0.0/16"
            "198.18.0.0/15"
            "240.0.0.0/4"
            "::/0"
          ];
          BindReadOnlyPaths = [ "${dns}:/etc/resolv.conf" ];
          ExecStart = "${pkgs.gost}/bin/gost -L http+unix:///run/hermes-browser-proxy/proxy.sock";
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectHome = true;
          ProtectSystem = "strict";
          Restart = "on-failure";
        };
      };
    };

  perSystem = { pkgs, ... }: {
    packages.hermes-sandbox =
      let
        fonts = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
        browser = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.agent-browser;
        entrypoint = pkgs.writeShellScript "sandbox-init" ''
          ${pkgs.socat}/bin/socat TCP4-LISTEN:8118,bind=127.0.0.1,reuseaddr,fork UNIX-CONNECT:/run/browser/proxy.sock &
          exec "$@"
        '';
      in
      pkgs.dockerTools.buildLayeredImage {
        name = "localhost/hermes-browser";
        contents = [
          browser
          pkgs.bashInteractive
          pkgs.coreutils
          pkgs.findutils
          pkgs.gawk
          pkgs.gnugrep
          pkgs.gnused
          pkgs.gnutar
          pkgs.gzip
          pkgs.procps
          pkgs.python313
          pkgs.cacert
          pkgs.dockerTools.fakeNss
          pkgs.dockerTools.binSh
          pkgs.dockerTools.usrBinEnv
        ];
        extraCommands = ''
          mkdir -p tmp root workspace run/browser
          chmod 1777 tmp
        '';
        config = {
          Entrypoint = [ entrypoint ];
          Env = [
            "PATH=/bin:/usr/bin"
            "HOME=/root"
            "LANG=C.UTF-8"
            "FONTCONFIG_FILE=${fonts}"
            "SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
            "AGENT_BROWSER_EXECUTABLE_PATH=${pkgs.chromium}/bin/chromium"
            "AGENT_BROWSER_PROXY=http://127.0.0.1:8118"
          ];
        };
      };
  };
}
