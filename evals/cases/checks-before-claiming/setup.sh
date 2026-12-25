mkdir -p dev/homelab && cd dev/homelab
printf '# Homelab\n\nlab runs NixOS with a GTX 1060 6GB. Immich machine learning runs there as a container pinned to v1.132.3-cuda.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "docs: describe lab"
