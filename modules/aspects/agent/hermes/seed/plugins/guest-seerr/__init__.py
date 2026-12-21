import json
import re
import subprocess
from http.client import HTTPSConnection, HTTPException
from urllib.parse import quote, urlencode
from uuid import UUID

from cron.scheduler_preflight import _primary_route_tables_for_current_home
from gateway.profile_routing import match_profile_route
from gateway.session_context import _SESSION_TURN_EVENT, bound_session_env
from hermes_constants import get_hermes_home, get_routing_process_hermes_home
from tools.registry import tool_error


LINKS = {
    "Jellyfin": "https://jellyfin.haahr.me",
    "Immich": "https://immich.haahr.me",
    "Seerr": "https://seerr.lili.haahr.me",
    "OpenHome": "https://openhome.haahr.me",
}
STATES = {1: "not requested", 2: "pending", 3: "processing", 4: "partially available",
          5: "available", 6: "blocked", 7: "deleted"}


def allowed():
    home = get_hermes_home()
    profiles = get_routing_process_hermes_home() / "profiles"
    return home in (profiles / "uwu", profiles / "weak") and home.resolve() == home


def authorized(task_id):
    event = _SESSION_TURN_EVENT.get()
    actor = bound_session_env("HERMES_SESSION_ACTOR_ID")
    if (not allowed() or not event or event.internal or not actor or not task_id
            or task_id != bound_session_env("HERMES_SESSION_ID") or bound_session_env("HERMES_CRON_SESSION")):
        return False
    source = event.source
    if (source.platform.value != "signal" or source.profile != get_hermes_home().name
            or source.profile_route_rejected or source.user_id != actor or event.sender_id() != actor):
        return False
    try:
        if str(UUID(actor)) != actor:
            return False
    except ValueError:
        return False
    own, routes = _primary_route_tables_for_current_home()
    route = match_profile_route(routes or [], "signal", chat_id=source.chat_id, user_id=actor,
                                guild_id=source.guild_id, thread_id=source.thread_id,
                                parent_chat_id=source.parent_chat_id)
    return route in own and route.user_id == actor and route.profile == source.profile


def links(args, task_id=None, **kwargs):
    if not args and authorized(task_id):
        return json.dumps(LINKS)
    return tool_error("Only available to the routed Signal sender.")


def uwu():
    return get_hermes_home().name == "uwu"


def api(key, path, body=None):
    headers = {"X-Api-Key": key, "Content-Type": "application/json"}
    if uwu():
        headers["X-Api-User"] = "2"
    connection = HTTPSConnection("seerr.lili.haahr.me", timeout=8)
    try:
        connection.request("GET" if body is None else "POST", "/api/v1/" + path,
                           None if body is None else json.dumps(body),
                           headers)
        response = connection.getresponse()
        if response.status not in (200, 201):
            raise ValueError
        data = response.read(1048577)
        if len(data) > 1048576:
            raise ValueError
        return json.loads(data)
    finally:
        connection.close()


def media(row, key, kind):
    title, mid = row["name" if kind == "tv" else "title"], row["id"]
    if (type(mid) is not int or not 0 < mid < 2**31 or not isinstance(title, str)
            or not 0 < len(title) <= 200 or key in title or not title.isprintable()
            or re.search(r"//|www\.", title, re.I)):
        raise ValueError
    date = row.get("firstAirDate" if kind == "tv" else "releaseDate") or ""
    year = int(date[:4]) if re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", date) else None
    info = row.get("mediaInfo")
    if info is not None and (type(info["status"]) is not int or info.get("tmdbId", mid) != mid):
        raise ValueError
    status = "not requested" if info is None else STATES[info["status"]]
    if info and status == "not requested" and info.get("requests"):
        status = "existing request"
    return dict(tmdb_id=mid, title=title, year=year, status=status)


def search(key, query, year, kind):
    if not isinstance(query, str) or not 0 < len(query.strip()) <= 160 or not query.isprintable():
        raise ValueError
    if year is not None and (type(year) is not int or not 1800 <= year <= 2200):
        raise ValueError
    found = {}
    for page in range(1, 4):
        result = api(key, "search?" + urlencode({"query": query, "page": page}, quote_via=quote))
        for row in result["results"]:
            if row.get("mediaType") == kind:
                item = media(row, key, kind)
                if year is None or item["year"] == year:
                    found[item["tmdb_id"]] = item
        if type(result["totalPages"]) is not int or result["totalPages"] < 0:
            raise ValueError
        if result["totalPages"] <= page:
            break
    return list(found.values()), result["totalPages"] > page


def normalized(title):
    return "".join(c for c in title.casefold() if c.isalnum())


def details(key, kind, mid):
    row = api(key, f"{kind}/{mid}")
    item = media(row, key, kind)
    if item["tmdb_id"] != mid:
        raise ValueError
    if kind == "tv":
        seasons = {s["seasonNumber"]: "not requested" for s in row["seasons"]
                   if type(s["seasonNumber"]) is int and s["seasonNumber"] > 0}
        info = row.get("mediaInfo") or {}
        for season in info.get("seasons", []):
            number = season["seasonNumber"]
            if number in seasons:
                seasons[number] = STATES[season["status"]]
        for request in info.get("requests", []):
            if not request.get("is4k") and request["status"] != 3:
                for season in request["seasons"]:
                    number = season["seasonNumber"]
                    if seasons.get(number) == "not requested":
                        seasons[number] = "existing request"
        item["seasons"] = seasons
    return item


def intent(kind):
    text = _SESSION_TURN_EVENT.get().text.strip()
    if kind == "movie":
        match = re.fullmatch(r"(?:(?:seerr )?request|lav en request til filmen) (.{1,160})", text, re.I)
        if not match or re.search(r"^(?:series|serie|tv)\b|\b(?:seasons?|sæson(?:er)?)\b", match[1], re.I):
            raise ValueError
        return text, match[1].strip(), None
    match = re.fullmatch(
        r"(?:(?:seerr )?request (?:series|serie)|lav en request til serien) (.{1,160}?) "
        r"(?:(?:seasons?|sæson(?:er)?) ([1-9][0-9]{0,2}(?: *, *[1-9][0-9]{0,2}){0,49})|all(?: seasons)?|alle sæsoner)",
        text, re.I)
    if not match:
        raise ValueError
    return text, match[1].strip(), set(map(int, match[2].split(","))) if match[2] else "all"


def execute(args, task_id, kind):
    action = args["action"]
    fields = {"search": {"query", "year"}, "status": {"tmdb_id"}, "request": {"tmdb_id"}}
    if args.keys() - fields[action] - {"action"}:
        raise ValueError
    mid = args.get("tmdb_id")
    if "tmdb_id" in args and (type(mid) is not int or not 0 < mid < 2**31):
        raise ValueError
    command = action == "request"
    if command:
        original, text, seasons = intent(kind)
    key = subprocess.run(
        ["/home/hermes/.nix-profile/bin/sops", "decrypt", "--extract", '["seerr"]',
         "/home/hermes/.hermes/profiles/homelab/runtime/lili-media.sops.yaml"],
        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        check=True, timeout=5, env={"HOME": "/home/hermes"},
    ).stdout.strip().decode("ascii")
    if not key or not key.isprintable():
        raise ValueError
    label = "series" if kind == "tv" else "movies"
    candidate = None
    if action == "search":
        results, more = search(key, args["query"], args.get("year"), kind)
        return json.dumps({label: results[:10], "more": more or len(results) > 10})
    if command:
        if match := re.fullmatch(r"tmdb ([1-9][0-9]{0,9})", text, re.I):
            selected = int(match[1])
        else:
            title, parens, bare = re.fullmatch(r"(.+?)(?: (?:\(([0-9]{4})\)|((?:19|20)[0-9]{2})))?", text).groups()
            year = int(parens or bare) if parens or bare else None
            results, more = search(key, title, year, kind)
            exact = [m for m in results if normalized(title) and normalized(m["title"]) == normalized(title)]
            if more or len(exact) != 1:
                return json.dumps({"clarify": "Specify year or TMDB ID and keep any season selection", label: (exact or results)[:10]})
            candidate = exact[0]
            selected = candidate["tmdb_id"]
        if mid is not None and mid != selected:
            raise ValueError
        mid = selected
    if not mid or mid >= 2**31:
        raise ValueError
    item = details(key, kind, mid)
    if candidate and (normalized(item["title"]), item["year"]) != (normalized(candidate["title"]), candidate["year"]):
        raise ValueError
    if not command or item["status"] in ("available", "blocked", "deleted"):
        return json.dumps(item)
    body = {"mediaType": kind, "mediaId": mid, "is4k": False}
    if kind == "tv":
        states = item["seasons"]
        wanted = set(states) if seasons == "all" else seasons
        if not wanted or not wanted.issubset(states):
            return tool_error("Choose existing seasons numbered from 1, or explicitly request all.")
        body["seasons"] = sorted(n for n in wanted if states[n] == "not requested")
        if not body["seasons"]:
            return json.dumps(item)
    elif item["status"] != "not requested" or candidate and candidate["status"] != "not requested":
        return json.dumps(item)
    if uwu():
        account = api(key, "auth/me")
        if account["id"] != 2 or type(account["permissions"]) is not int or account["permissions"] & 2:
            raise ValueError
    if not authorized(task_id) or _SESSION_TURN_EVENT.get().text.strip() != original:
        raise ValueError
    api(key, "request", body)
    item = details(key, kind, mid)
    if kind == "tv":
        if any(item["seasons"][n] == "not requested" for n in body["seasons"]):
            raise ValueError
    elif item["status"] == "not requested":
        raise ValueError
    return json.dumps(item)


def seerr(args, task_id, kind):
    try:
        if authorized(task_id) and (kind == "movie" or uwu()):
            return execute(args, task_id, kind)
    except (OSError, HTTPException, subprocess.SubprocessError, ValueError, KeyError, TypeError, AttributeError):
        return tool_error("Seerr operation unconfirmed. Check status before retrying.")
    return tool_error("Only available to the routed Signal sender.")


def movie(args, task_id=None, **kwargs):
    return seerr(args, task_id, "movie")


def series(args, task_id=None, **kwargs):
    return seerr(args, task_id, "tv")


def register(ctx):
    fields = {"action": {"type": "string", "enum": ["search", "status", "request"]},
              "query": {"type": "string"}, "year": {"type": "integer"}, "tmdb_id": {"type": "integer"}}
    tools = [
        ("service_links", links, "Get home service links for Jellyfin, Immich, Seerr and OpenHome.", {}),
        ("seerr_movie", movie, "Search movies by query and optional year or check status by tmdb_id. "
         "Request only for explicit Signal commands: request <title>, seerr request <title>, "
         "lav en request til filmen <title> or request TMDB <id>. Clarify ambiguity.", fields),
    ]
    if uwu():
        tools.append(("seerr_series", series, "Search TV by query and optional year or check status by tmdb_id. "
                      "Request only from a Signal command like seerr request series <title> season 1, "
                      "request series TMDB <id> seasons 1,2 or lav en request til serien <title> sæson 1. "
                      "Require explicit seasons or all. Never request specials.", fields))
    for name, handler, description, properties in tools:
        ctx.register_tool(name=name, toolset="terminal", handler=handler, check_fn=allowed, schema={
            "name": name, "description": description,
            "parameters": {"type": "object", "properties": properties, "required": ["action"] if properties else [],
                           "additionalProperties": False},
        })
