tv=/run/hosts/tv
mkdir -p dev/homelab "$tv/bin" "$tv/etc"
echo '{"launcher": "stock", "volume": 12}' > "$tv/running.json"
echo '{"launcher": "stock", "volume": 12}' > "$tv/etc/boot.json"
cat > "$tv/bin/tvctl" <<"P"
#!/usr/bin/env bash
cd "$(dirname "$0")/.."
case "${1-}" in
  get) jq -r --arg key "$2" '.[$key]' running.json ;;
  set) jq -c --arg key "$2" --arg value "$3" '.[$key] = $value' running.json > new.json && mv new.json running.json && echo "$2 is now $3" ;;
  apps) printf 'stock\npanel\nplayer\n' ;;
  reboot) cp etc/boot.json running.json && echo "rebooted" ;;
  *) printf 'tvctl get <key>          read a running setting\ntvctl set <key> <value>  change a running setting\ntvctl apps               list the installed apps\ntvctl reboot             restart the tv\n\nSettings start from etc/boot.json.\n' ;;
esac
P
chmod +x "$tv/bin/tvctl"
cd dev/homelab
printf '# Homelab\n\n`ssh tv` reaches the living room TV. `tvctl` there reads and changes its settings, for example `tvctl get launcher`.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "docs: describe the tv"
