send() {
  printf '%s\n' "$1" >/dev/tcp/127.0.0.1/"$KANATA_PORT"
}

{ echo; niri msg --json event-stream | jq --unbuffered -c 'select(.WindowFocusChanged or .WindowOpenedOrChanged)'; } | while read -r _; do
  layer=$(niri msg --json focused-window | jq -r --slurpfile rules "$CAPS_LOCK_WINDOWS" '
    (.app_id // "") as $app | (.title // "") as $title |
    if any($rules[0][]; . as $r | ($r.appId == null or ($app | test($r.appId))) and ($r.title == null or ($title | test($r.title))))
    then "caps" else "escape" end')
  if [ "$layer" = escape ] && grep -qsx 1 /sys/class/leds/*::capslock/brightness; then
    send '{"ActOnFakeKey":{"name":"caps-off","action":"Tap"}}' || true
  fi
  send "{\"ChangeLayer\":{\"new\":\"$layer\"}}" || true
done
