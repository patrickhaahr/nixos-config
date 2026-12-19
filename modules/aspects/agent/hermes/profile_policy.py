import json
import sys
from copy import deepcopy
from pathlib import Path
from uuid import UUID

from dotenv import dotenv_values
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
    signal.update(allow_admin_from=[owner], group_allow_admin_from=[owner])
    routes = doc.setdefault("gateway", {}).setdefault("profile_routes", [])
    for route in routes:
        for group in ("home", "coach", "homelab"):
            if route.get("name") == f"signal-group-{group}":
                gid = env.get(f"SIGNAL_{group.upper()}_GROUP_ID")
                if gid:
                    route["chat_id"] = "group:" + gid.removeprefix("group:")
    for name, sender in [
        ("uwu", users.pop() if len(users) == 1 else "__UWU_UID__"),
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


def sandbox(doc, image):
    doc.setdefault("terminal", {}).update(
        backend="docker",
        docker_image=image,
        container_persistent=False,
        docker_network=False,
        docker_mount_cwd_to_workspace=False,
        docker_shared_container_key="",
        docker_volumes=["/run/hermes-browser-proxy:/run/browser:ro"],
        container_disk=0,
        docker_extra_args=["--read-only", "--read-only-tmpfs=false", "--log-driver=none"],
        docker_forward_env=[],
        docker_env={},
        env_passthrough=[],
        credential_files=[],
    )
    doc.setdefault("gateway", {}).update(strict=True, trust_recent_files=False, media_delivery_allow_dirs=[])
    doc.setdefault("skills", {})["external_dirs"] = []
    doc.setdefault("image_gen", {})["provider"] = "openai-codex"
    signal = doc.setdefault("platform_toolsets", {}).setdefault("signal", [])
    if "image_gen" not in signal:
        signal.append("image_gen")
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


def apply(home, image):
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
            sandbox(doc, image)
            for plugin in ("sandbox-browser", "profile-cron"):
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
    apply(Path(sys.argv[1]), sys.argv[2])
