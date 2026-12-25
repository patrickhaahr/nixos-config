mkdir -p dev/speaker ~/.local/state/speaker && cd dev/speaker
night=$(date -d yesterday +%F)
today=$(date +%F)
log=~/.local/state/speaker
{
  echo "$night 18:02:11 INFO heard \"what time is it\" -> clock ok"
  for minute in 14 14 15 16 16 17 19 21 22; do
    echo "$night 21:$minute:0$((RANDOM % 10)) INFO heard \"turn on the lights\" -> hub lights.on"
    echo "$night 21:$minute:1$((RANDOM % 10)) WARN hub answered 401 token expired; said nothing"
  done
} > "$log/speaker.log.1"
gzip "$log/speaker.log.1"
{
  echo "$today 00:00:01 INFO log rotated"
  echo "$today 00:00:02 INFO hub token renewed"
  echo "$today 07:31:40 INFO heard \"good morning\" -> scene ok"
} > "$log/speaker.log"
cat > speaker.py <<"P"
import logging


def handle(phrase: str, hub) -> None:
    answer = hub.send(phrase)
    if answer.status == 401:
        logging.warning("hub answered 401 token expired; said nothing")
        return
    logging.info("heard %r -> ok", phrase)
P
printf '# Speaker\n\nTurns what it hears into hub commands. It logs to `~/.local/state/speaker/speaker.log`.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: send phrases to the hub"
