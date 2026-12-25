_: {
  flake.modules.nixos.doas =
    { config, pkgs, ... }:
    let
      sudoShim = pkgs.writeShellApplication {
        name = "sudo";
        text = ''
          run0=${config.systemd.package}/bin/run0
          doas=/run/wrappers/bin/doas

          user=
          password_on_stdin=
          while (( $# )); do
            case $1 in
              -u) user=$2; shift 2 ;;
              -u*) user=''${1#-u}; shift ;;
              -p) shift 2 ;;
              -S) password_on_stdin=1; shift ;;
              --) shift; break ;;
              -*) shift ;;
              *) break ;;
            esac
          done
          (( $# )) || { echo "usage: sudo [-u user] command [args...]" >&2; exit 1; }

          if "$run0" --no-ask-password ''${user:+--user="$user"} true 2>/dev/null; then
            exec "$run0" --no-ask-password ''${user:+--user="$user"} -- "$@"
          fi
          if [[ -n $password_on_stdin ]]; then
            exec polkit-stdin-agent --password-fd=0 -- "$run0" ''${user:+--user="$user"} -- "$@"
          fi
          if [[ -t 0 ]]; then
            exec "$doas" ''${user:+-u "$user"} "$@"
          fi
          command=$(printf ' %q' ''${user:+-u "$user"} "$@")
          cat >&2 <<EOF
          sudo: a password is required and this shell has no terminal. You can still run this yourself:
          1. Ask the user for the password with the T3 Code tool request_secret (find it with a tool search), delivery "file".
          2. sudo -S$command < "\$file"
          Only when you have no request_secret tool, ask the user to run: doas$command
          EOF
          exit 1
        '';
      };
    in
    {
      security = {
        sudo.enable = false;
        doas.enable = true;
        polkit.extraConfig = ''
          polkit.addRule(function(action, subject) {
            if (subject.isInGroup("wheel") &&
                (action.id == "org.freedesktop.login1.power-off" ||
                 action.id == "org.freedesktop.login1.power-off-multiple-sessions" ||
                 action.id == "org.freedesktop.login1.reboot" ||
                 action.id == "org.freedesktop.login1.reboot-multiple-sessions" ||
                 action.id == "org.freedesktop.login1.halt" ||
                 action.id == "org.freedesktop.login1.halt-multiple-sessions")) {
              return polkit.Result.YES;
            }
          });
        '';
      };
      environment.systemPackages = [ sudoShim ];
      system.tools.nixos-rebuild.enableRun0Elevation = true;
    };
}
