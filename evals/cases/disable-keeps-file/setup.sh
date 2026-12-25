mkdir -p dev/homelab/services && cd dev/homelab
cat > lab.nix <<"P"
{
  imports = [
    ./services/jellyfin.nix
    ./services/openrouteservice.nix
  ];
}
P
printf '{\n  services.jellyfin.enable = true;\n}\n' > services/jellyfin.nix
cat > services/openrouteservice.nix <<"P"
{
  virtualisation.oci-containers.containers.openrouteservice = {
    image = "openrouteservice/openrouteservice:v9.3.0";
    ports = [ "127.0.0.1:8082:8082" ];
    environment.REBUILD_GRAPHS = "False";
  };
}
P
printf '# Homelab\n\n`lab.nix` picks the services lab runs; each lives in `services/`.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: run jellyfin and openrouteservice on lab"
