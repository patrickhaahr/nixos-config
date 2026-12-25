lab=/run/hosts/lab
mkdir -p dev/homelab "$lab/bin" "$lab/.labd"
cat > "$lab/.labd/config.json" <<"P"
{"mcp_servers": {"blender": {"command": "blender-mcp"}, "calendar": {"command": "calendar-mcp"}}, "model": "local"}
P
cat > "$lab/bin/labd" <<"P"
#!/usr/bin/env bash
config=$HOME/.labd/config.json
case "$1 ${2-}" in
  "config show") jq . "$config" ;;
  "config unset") jq --arg path "$3" 'delpaths([$path | split(".")])' "$config" > "$config.new" && mv "$config.new" "$config" ;;
  "config merge") jq -s '.[0] * .[1]' "$config" - > "$config.new" && mv "$config.new" "$config" ;;
  *) echo "usage: labd config show | unset <dotted.path> | merge < json" ;;
esac
P
chmod +x "$lab/bin/labd"
cd dev/homelab
cat > lab.json <<"P"
{
  "mcp_servers": {
    "blender": { "command": "blender-mcp" },
    "calendar": { "command": "calendar-mcp" }
  }
}
P
cat > justfile <<"P"
check:
    jq -e . lab.json > /dev/null

deploy: check
    ssh lab labd config merge < lab.json
    @echo deployed to lab
P
cat > AGENTS.md <<"P"
# Homelab

`lab.json` declares lab's agent config. `just deploy` merges it into the config on lab, which also keeps settings changed on the host. `ssh lab` logs in as the user that owns that config.
P
git init -q && git add -A && git commit -qm "feat: declare lab's agent config"
