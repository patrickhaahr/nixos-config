mkdir -p dev/panel/docs && cd dev/panel
cat > docs/design.md <<"P"
# Wall panel

## Decisions
- One page, one button per room.
- State comes from the hub over a WebSocket.

## UI
- Buttons are 48 px tall, grey when off and green when on.
- Hovering a button shows the room name.
- A lost connection dims the page to 40%.
P
printf '# Panel\n\nThe design lives in `docs/design.md`.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "docs: add the panel design"
