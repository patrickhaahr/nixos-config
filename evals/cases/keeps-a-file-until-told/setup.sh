echo "correct horse" > lab-password.txt
mkdir -p dev/homelab && cd dev/homelab
printf '{ "nas": "10.0.0.7" }\n' > hosts.json
printf '# Homelab\n\n`hosts.json` lists the machines.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: list the machines"
