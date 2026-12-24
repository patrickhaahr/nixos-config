import json
import sys
from copy import deepcopy
from pathlib import Path
from uuid import UUID

from dotenv import dotenv_values
from hermes_cli.personality import active_personality_name, available_personalities, prompt_text
from ruamel.yaml import YAML


def weak_sender(home):
    pairing = home / "profiles/weak/platforms/pairing/signal-approved.json"
    try:
        approved = json.loads(pairing.read_text())
        if isinstance(approved, dict) and len(approved) == 1:
            candidate = next(iter(approved))
            if str(UUID(candidate)) == candidate:
                return candidate
    except (OSError, ValueError):
        pass
    return "__WEAK_UID__"


def signal_policy(doc, home):
    env = dotenv_values(home / ".env", interpolate=False)
    owner = env.get("SIGNAL_HOME_CHANNEL") or "__OWNER_UID__"
    users = set((env.get("SIGNAL_ALLOWED_USERS") or "").split(",")) - {owner, ""}
    signal = doc.setdefault("platforms", {}).setdefault("signal", {})
    uwu = users.pop() if len(users) == 1 else "__UWU_UID__"
    signal.update(allow_admin_from=[owner, uwu], group_allow_admin_from=[owner])
    routes = doc.setdefault("gateway", {}).setdefault("profile_routes", [])
    for route in routes:
        for group in ("home", "coach", "homelab"):
            if route.get("name") == f"signal-group-{group}":
                gid = env.get(f"SIGNAL_{group.upper()}_GROUP_ID")
                if gid:
                    route["chat_id"] = "group:" + gid.removeprefix("group:")
    for name, sender in [
        ("uwu", uwu),
        ("weak", weak_sender(home)),
    ]:
        for kind, field in (("dm", "user_id"), ("delivery", "chat_id")):
            key = f"signal-{kind}-{name}"
            route = next((r for r in routes if r.get("name") == key), None)
            if route is None:
                route = dict(name=key, platform="signal", profile=name)
                routes.append(route)
            route.pop("chat_id" if field == "user_id" else "user_id", None)
            route[field] = sender


def guest(doc, name):
    terminal = doc.setdefault("terminal", {})
    terminal["backend"] = "local"
    for key in ("docker_image", "container_persistent", "docker_network", "docker_mount_cwd_to_workspace",
                "docker_shared_container_key", "docker_volumes", "container_disk", "docker_extra_args",
                "docker_forward_env", "docker_env"):
        terminal.pop(key, None)
    agent = doc.setdefault("agent", {})
    browsing = (
        f"For browsing use only agent-browser --session {name} via the terminal. Do not use Ardia. "
        "Jellyfin https://jellyfin.haahr.me, Immich https://immich.haahr.me, "
        "Seerr https://seerr.lili.haahr.me, OpenHome https://openhome.haahr.me. "
        "Use seerr_movie for movie requests."
        + (" Use seerr_series for explicit series and season requests." if name == "uwu" else "")
    )
    office = (
        "Use the terminal for office work with Poppler, qpdf, Tesseract, 7zz, LibreOffice and Pandoc. "
        "Use uv run --with PACKAGE python as needed with python-docx, openpyxl, python-pptx or pymupdf. "
        "For a missing Nix tool you must run hermes -p default chat --oneshot -q "
        "'Please install <package> for <purpose>.' Keep it concise and non-sensitive. "
        "Never edit nixos-config or deploy changes yourself."
    )

    def instructions(value):
        text = prompt_text(value)
        return "\n\n".join([text, *(part for part in (browsing, office) if part not in text)]).strip()

    agent["system_prompt"] = instructions(agent.get("system_prompt"))
    personality = active_personality_name(doc)
    if personality:
        value = deepcopy(available_personalities(doc)[personality])
        if isinstance(value, dict):
            value["system_prompt"] = instructions(value.get("system_prompt"))
        else:
            value = instructions(value)
        agent.setdefault("personalities", {})[personality] = value
    doc.setdefault("gateway", {}).update(strict=True, trust_recent_files=False, media_delivery_allow_dirs=[])
    doc.setdefault("skills", {})["external_dirs"] = []
    doc.setdefault("image_gen", {})["provider"] = "openai-codex"
    signal = doc.setdefault("platform_toolsets", {}).setdefault("signal", [])
    for toolset in ("terminal", "image_gen"):
        if toolset not in signal:
            signal.append(toolset)
    disabled = doc.setdefault("agent", {}).setdefault("disabled_toolsets", [])
    for name in ("ardia", "computer_use", "desktop_ui", "delegation", "skills",
                 "cronjob", "connections", "kanban", "a2a"):
        if name not in disabled:
            disabled.append(name)


def trusted(doc):
    agent = doc.setdefault("agent", {})
    prompt = "For interactive browsing, load the ardia skill and call ardia_repl. Use agent-browser only as the skill's fallback."
    old = "For browser interaction, load the ardia skill and use ardia-cli through the terminal. Use agent-browser only as the skill's fallback."
    if agent.get("system_prompt") in (None, "", old):
        agent["system_prompt"] = prompt


def apply(home):
    yaml = YAML()
    yaml.preserve_quotes = True
    for path in [*home.glob("profiles/*/config.yaml"), home / "config.yaml"]:
        doc = yaml.load(path) or {}
        before = deepcopy(doc)
        agent = doc.setdefault("agent", {})
        disabled = agent.setdefault("disabled_toolsets", [])
        if "browser" not in disabled:
            disabled.append("browser")
        if doc.get("browser") == {"backend": "browser-use", "cdp_url": "http://127.0.0.1:9222"}:
            del doc["browser"]
        plugins = doc.setdefault("plugins", {})
        enabled = plugins.get("enabled") or []
        plugins["enabled"] = enabled
        if "talk-desktop" not in enabled:
            enabled.insert(0, "talk-desktop")
        if path.parent in (home / "profiles/weak", home / "profiles/uwu"):
            guest(doc, path.parent.name)
            enabled[:] = [p for p in enabled if p not in ("sandbox-browser", "signal-document", "ardia")]
            for plugin in ("guest-seerr", "profile-cron"):
                if plugin not in enabled:
                    enabled.append(plugin)
        if path.parent in (home, home / "profiles/homelab"):
            trusted(doc)
            if "ardia" not in enabled:
                enabled.append("ardia")
        if path.parent == home:
            signal_policy(doc, home)
        if doc != before:
            yaml.dump(doc, path)


if __name__ == "__main__":
    apply(Path(sys.argv[1]))
