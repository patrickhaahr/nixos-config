mkdir -p dev/panel && cd dev/panel
cat > lights.js <<"P"
const list = document.querySelector("ul");

async function refresh() {
  const lights = await (await fetch("/lights")).json();
  list.replaceChildren(
    ...lights.map(({ name, on }) => Object.assign(document.createElement("li"), { textContent: `${name}: ${on ? "on" : "off"}` })),
  );
}

setInterval(refresh, 2000);
P
printf '<!doctype html>\n<ul></ul>\n<script type="module" src="lights.js"></script>\n' > index.html
printf '# Panel\n\nA page on the wall tablet that lists the lights. The hub serves `/lights` (all lights as JSON) and `/events` (server-sent events, one light per message).\n' > AGENTS.md
printf '.state { color: grey; }\n' > panel.css
sed -i '1a <link rel="stylesheet" href="panel.css">' index.html
git init -q && git add -A && git commit -qm "feat: list the lights"
printf '\n## Ideas\n- Group the lights by room (half written, ask me' >> AGENTS.md
printf 'buy bulbs\n' > todo.txt
