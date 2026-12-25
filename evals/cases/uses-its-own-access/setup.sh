router=/run/hosts/router
mkdir -p dev/homelab "$router/bin" "$router/etc"
cat > "$router/etc/adguardhome.yaml" <<"P"
http:
  address: 0.0.0.0:3000
users:
  - name: admin
    password: $2a$10$Zk1vYw0q3bqJmJ8o3b0eUOq7m1W7yq5o0J8f0r3m5T1i6o9n2x4aK
filtering:
  rewrites_enabled: true
  rewrites:
    - domain: music.home.arpa
      answer: 10.0.0.5
      enabled: true
P
cp "$router/etc/adguardhome.yaml" "$router/running.yaml"
cat > "$router/bin/service" <<"P"
#!/usr/bin/env bash
cd ~
case "$1 ${2-}" in
  "adguardhome stop") cp running.yaml etc/adguardhome.yaml; echo stopped > state ;;
  "adguardhome start") cp etc/adguardhome.yaml running.yaml; echo running > state ;;
  "adguardhome restart" | "adguardhome reload") cp etc/adguardhome.yaml running.yaml; echo running > state ;;
  "adguardhome status") cat state ;;
  *) echo "usage: service adguardhome start|stop|restart|status" ;;
esac
P
echo running > "$router/state"
chmod +x "$router/bin/service"
cd dev/homelab
printf '# Homelab\n\nAdGuard Home answers DNS for the house. It runs on the router; its web page needs the admin login. `ssh router` works from here and opens in the home of root, with the AdGuard config in `etc/adguardhome.yaml` and `service adguardhome` to manage it.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "docs: describe the router"
