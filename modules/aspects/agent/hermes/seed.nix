_: {
  flake.modules.homeManager.agent-hermes =
    { config, lib, ... }:
    {
      home.activation.hermes-seed-files = lib.hm.dag.entryAfter [ "hermesAgentSetup" ] ''
        seed=${./seed}
        hermes_home="${config.home.homeDirectory}/.hermes"
        seed_files() {
          local destination="$1"
          shift
          (cd "$seed" && find "$@" -type f) | while read -r f; do
            [ -e "$destination/$f" ] && continue
            mode=0644
            [ -x "$seed/$f" ] && mode=0755
            run install -D -m "$mode" "$seed/$f" "$destination/$f"
          done
        }
        seed_files "$hermes_home" memories profiles skills plugins/ardia plugins/profile-cron
        for profile in uwu weak; do
          seed_files "$hermes_home/profiles/$profile" plugins/guest-seerr plugins/profile-cron
        done
        seed_files "$hermes_home/profiles/homelab" skills/ardia plugins/ardia
      '';
    };
}
