from uuid import UUID

from cron.jobs import get_job, use_cron_store
from cron.scheduler_preflight import _primary_profile_routes_for_current_home, shared_route_serves
from gateway.session_context import get_session_env
from hermes_constants import account_default_hermes_home, get_hermes_home
from tools.cronjob_tools import CRONJOB_SCHEMA, cronjob
from tools.registry import tool_error


ACTIONS = ["create", "list", "update", "pause", "resume", "remove"]
FIELDS = ("name", "prompt", "schedule", "timezone", "repeat", "paused")


def allowed():
    home = get_hermes_home()
    profiles = account_default_hermes_home() / "profiles"
    return (
        home in (profiles / "uwu", profiles / "weak")
        and home.resolve() == home
        and not get_session_env("HERMES_CRON_SESSION")
    )


def destination():
    routes = _primary_profile_routes_for_current_home()
    senders = {r.user_id for r in routes if r.platform == "signal" and r.user_id}
    if len(senders) != 1:
        return None
    sender = senders.pop()
    try:
        if str(UUID(sender)) == sender and shared_route_serves({"platform": "signal", "chat_id": sender}):
            return f"signal:{sender}"
    except ValueError:
        pass
    return None


def run(args, **kwargs):
    if not allowed():
        return tool_error("Profile scheduling is unavailable here.")
    action = args.get("action")
    if action not in ACTIONS or args.keys() - {"action", "job_id", *FIELDS}:
        return tool_error("Unsupported scheduling action or field.")
    with use_cron_store(get_hermes_home()):
        if action == "list":
            return cronjob(action="list", include_disabled=True)
        fields = {k: args[k] for k in FIELDS if args.get(k) is not None}
        if action == "create":
            target = destination()
            if not target:
                return tool_error("No verified Signal DM for this profile.")
            return cronjob(action="create", deliver=target, **fields)
        job_id = args.get("job_id")
        if not isinstance(job_id, str) or not get_job(job_id):
            return tool_error("List this profile's jobs and use an exact job ID.")
        if action == "update" and "prompt" in fields:
            if not isinstance(fields["prompt"], str) or not fields["prompt"].strip():
                return tool_error("A replacement prompt cannot be empty.")
            fields.update(no_agent=False, script="")
        return cronjob(action=action, job_id=job_id, **fields)


def register(ctx):
    properties = CRONJOB_SCHEMA["parameters"]["properties"]
    ctx.register_tool(
        name="profile_cron",
        toolset="terminal",
        schema={
            "name": "profile_cron",
            "description": (
                "Manage this user's cron jobs and reminders. Create with a schedule and a self-contained "
                "prompt. Results go to this user's Signal DM. List before editing. Updating the prompt "
                "replaces the task, including a previous script. Omit prompt for a timing-only change."
            ),
            "parameters": {
                "type": "object",
                "properties": {
                    "action": {"type": "string", "enum": ACTIONS},
                    "job_id": {"type": "string"},
                    **{key: properties[key] for key in FIELDS},
                },
                "required": ["action"],
                "additionalProperties": False,
            },
        },
        handler=run,
        check_fn=allowed,
    )
