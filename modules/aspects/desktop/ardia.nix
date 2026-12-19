{ inputs, self, ... }: {
  flake.modules.nixos.ardia =
    { pkgs, ... }:
    {
      environment.systemPackages = [ inputs.ardia.packages.${pkgs.stdenv.hostPlatform.system}.default ];
    };

  flake.modules.nixos.ardia-remote = { pkgs, ... }: {
    environment.systemPackages = [ self.packages.${pkgs.stdenv.hostPlatform.system}.ardia-remote ];
  };

  perSystem =
    { pkgs, lib, ... }:
    let
      withSocket = listener: client: ''
        set -eu
        umask 077
        dir=$(mktemp -d "$XDG_RUNTIME_DIR/ardia-remote.XXXXXXXX")
        ${listener} &
        server=$!
        cleanup() {
          kill "$server" 2>/dev/null || true
          wait "$server" || true
          rm -rf "$dir"
        }
        trap cleanup EXIT
        until [ -S "$dir/display" ]; do
          kill -0 "$server" || exit 1
          sleep 0.05
        done
        ${client}
      '';
      serve = withSocket ''wayvnc -u -e -R -n "Ardia on Zaza" -S "$dir/control" "$dir/display" >&2'' ''socat STDIO UNIX-CONNECT:"$dir/display"'';
      remote = "systemctl --user start ardia.service && hermes-session nix shell nixpkgs#wayvnc nixpkgs#socat -c bash -c ${lib.escapeShellArg serve}";
      bridge = pkgs.writeShellScript "ardia-ssh" ''
        exec ${pkgs.openssh}/bin/ssh -T -o ServerAliveInterval=15 hermes ${lib.escapeShellArg remote}
      '';
    in
    {
      packages.ardia-remote = pkgs.writeShellApplication {
        name = "ardia-remote";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.socat
          pkgs.tigervnc
        ];
        text = withSocket ''socat UNIX-LISTEN:"$dir/display" EXEC:${bridge}'' ''
          vncviewer -SendClipboard=1 -AcceptClipboard=0 -SendPrimary=0 -SetPrimary=0 \
            -ReconnectOnError=0 -AlertOnFatalError=0 "$dir/display"
        '';
      };
    };
}
