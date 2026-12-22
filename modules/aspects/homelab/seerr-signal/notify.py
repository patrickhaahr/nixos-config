import hmac
import json
import os
import re
import sqlite3
import sys
import time
from http.client import HTTPConnection, HTTPSConnection
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from threading import Thread
from urllib.parse import urlencode

EVENTS = {
    "MEDIA_AUTO_APPROVED": "approved",
    "MEDIA_APPROVED": "approved",
    "MEDIA_AVAILABLE": "ready",
}


def unique(pairs):
    if len(dict(pairs)) != len(pairs):
        raise ValueError("duplicate key")
    return dict(pairs)


def positive(value):
    return type(value) is int and value > 0


def routes(config):
    result = {}
    for key in ("token", "seerrKey", "jellyfinKey", "account"):
        if not isinstance(config[key], str) or not config[key].strip():
            raise ValueError(key)
    for name in ("patrick", "eda"):
        user = config[name]["requester"]
        dm = config[name]["dm"]
        if not positive(user) or user in result:
            raise ValueError("ambiguous requester")
        if name == "patrick" and dm == "noteToSelf":
            result[user] = dm
            continue
        dm = dm.lower()
        if dm in result.values():
            raise ValueError("ambiguous route")
        if not re.fullmatch(r"[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}", dm):
            raise ValueError("expected Signal ACI")
        result[user] = dm
    return result


def event(payload):
    kind = EVENTS.get(payload["notification_type"])
    if not kind:
        return None
    value = payload["request_id"]
    if isinstance(value, str) and re.fullmatch("[1-9][0-9]{0,15}", value):
        value = int(value)
    if not positive(value) or value >= 2**53:
        raise ValueError("request_id")
    return value, kind


class Retry(Exception):
    pass


def api(connection, path, headers, body=None):
    try:
        connection.request("GET" if body is None else "POST", path, body, headers)
        response = connection.getresponse()
        if response.status != 200:
            raise Retry
        return json.loads(response.read(), object_pairs_hook=unique)
    finally:
        connection.close()


def library(media, seasons, get):
    tmdb = str(media["tmdbId"])
    movie = media["mediaType"] == "movie"
    items = get("/Items", Recursive=True, IncludeItemTypes="Movie" if movie else "Series",
                AnyProviderIdEquals="tmdb." + tmdb, Fields="ProviderIds", IsMissing=False)
    matches = [item for item in items["Items"]
               if item["ProviderIds"].get("Tmdb") == tmdb
               and item["Type"] == ("Movie" if movie else "Series")
               and item.get("LocationType") == "FileSystem"]
    if len(matches) != 1:
        raise Retry
    item = matches[0]
    if not re.fullmatch("[a-fA-F0-9]{32}", item["Id"]):
        raise Retry
    if not movie:
        episodes = get("/Shows/" + item["Id"] + "/Episodes", IsMissing=False)
        present = {ep["ParentIndexNumber"] for ep in episodes["Items"]
                   if ep.get("LocationType") == "FileSystem" and ep["Type"] == "Episode"}
        if not seasons <= present:
            raise Retry
    return item


def notification(job, request, mapping, get):
    number, kind = job
    user = request["requestedBy"]["id"]
    if not positive(user) or user not in mapping:
        return None
    if not positive(request["id"]) or request["id"] != number:
        return None
    status = request["status"]
    if status == 1:
        raise Retry
    if not positive(status) or status not in (2, 5):
        return None
    if kind == "ready" and status != 5:
        raise Retry
    media = request["media"]
    if media["mediaType"] not in ("tv", "movie") or not positive(media["tmdbId"]):
        return None
    seasons = set()
    if media["mediaType"] == "tv":
        seasons = {s["seasonNumber"] for s in request["seasons"]}
        if kind == "ready" and any(
            not positive(s.get("status")) or s["status"] != 5 for s in request["seasons"]
        ):
            raise Retry
        if not seasons or not all(positive(s) for s in seasons):
            return None
    path = f'/{media["mediaType"]}/{media["tmdbId"]}'
    suffix = " (seasons " + ", ".join(map(str, sorted(seasons))) + ")" if seasons else ""
    if kind == "approved":
        details = get("/api/v1" + path)
        title = details["title" if media["mediaType"] == "movie" else "name"]
        message = f"Approved: {title}{suffix}"
    else:
        item = library(media, seasons, get)
        message = (f'Ready on Jellyfin: {item["Name"]}{suffix}\n'
                   f'https://jellyfin.haahr.me/web/#/details?id={item["Id"]}')
    return mapping[user], message


def deliver(job, host, config, mapping):
    def get(path, **params):
        if path.startswith("/api/v1/"):
            return api(HTTPSConnection(host, timeout=10), path, {"X-Api-Key": config["seerrKey"]})
        return api(HTTPConnection("127.0.0.1", 8096, timeout=10), path + "?" + urlencode(params),
                   {"Authorization": f'MediaBrowser Token="{config["jellyfinKey"]}"'})

    result = notification(job, get(f"/api/v1/request/{job[0]}"), mapping, get)
    if result is None:
        return
    dm, message = result
    target = {"noteToSelf": True} if dm == "noteToSelf" else {"recipient": [dm]}
    body = json.dumps(dict(jsonrpc="2.0", id="notify", method="send",
                           params=dict(account=config["account"], message=message, **target)))
    reply = api(HTTPConnection("127.0.0.1", 8080, timeout=30), "/api/v1/rpc",
                {"Content-Type": "application/json"}, body)
    if reply.get("id") != "notify" or "error" in reply:
        raise Retry
    result = reply["result"]
    if not positive(result.get("timestamp")) or any(
        entry.get("type") != "SUCCESS" for entry in result.get("results", [])
    ):
        raise Retry


def database(path):
    db = sqlite3.connect(path)
    db.execute("""CREATE TABLE IF NOT EXISTS jobs
        (number INTEGER, kind TEXT, created REAL, due REAL, delay INTEGER,
         PRIMARY KEY(number, kind))""")
    return db


def enqueue(db, job, now):
    with db:
        db.execute("INSERT OR IGNORE INTO jobs VALUES (?, ?, ?, ?, 30)", (*job, now, now))


def process(db, send, now):
    row = db.execute("""SELECT number, kind, delay FROM jobs
        WHERE due <= ? AND created > ? ORDER BY due, rowid LIMIT 1""", (now, now - 21600)).fetchone()
    if not row:
        return
    job = row[:2]
    due = None
    try:
        send(job)
    except Exception as error:
        print("Retrying", job[1], type(error).__name__, flush=True)
        due = now + row[2]
    with db:
        db.execute("""UPDATE jobs SET due=?, delay=min(delay*2, 900)
            WHERE number=? AND kind=?""", (due, *job))
        if due is None and job[1] == "ready":
            db.execute("INSERT OR REPLACE INTO jobs VALUES (?, 'approved', ?, NULL, 0)",
                       (job[0], now))


class Handler(BaseHTTPRequestHandler):
    timeout = 5

    def log_message(self, *args):
        pass

    def do_POST(self):
        if self.path != "/webhook":
            return self.send_error(404)
        auth = self.headers.get_all("Authorization", [])
        if len(auth) != 1 or not hmac.compare_digest(auth[0].encode(), self.server.auth):
            return self.send_error(401)
        try:
            length = int(self.headers["Content-Length"])
            if not 0 < length <= 16384:
                return self.send_error(413)
            job = event(json.loads(self.rfile.read(length), object_pairs_hook=unique))
        except (ValueError, KeyError, TypeError, RecursionError):
            return self.send_error(400)
        if job:
            enqueue(self.server.db, job, time.time())
        self.send_response(202 if job else 204)
        self.end_headers()


def serve(host):
    config = json.loads((Path(os.environ["CREDENTIALS_DIRECTORY"]) / "config").read_text(),
                        object_pairs_hook=unique)
    mapping = routes(config)
    with HTTPServer(("127.0.0.1", 18764), Handler) as server:
        server.auth = ("Bearer " + config["token"]).encode()

        def listen():
            server.db = database("jobs.db")
            server.serve_forever()

        db = database("jobs.db")
        listener = Thread(target=listen, daemon=True)
        listener.start()
        while listener.is_alive():
            process(db, lambda job: deliver(job, host, config, mapping), time.time())
            time.sleep(2)
        raise RuntimeError("listener exited")


if __name__ == "__main__":
    if sys.argv[1:] == ["--dry-run"]:
        data = json.load(sys.stdin, object_pairs_hook=unique)
        job = event(data["payload"])
        mapping = routes(data["config"])
        result = job and notification(job, data["request"], mapping,
                                      lambda path, **params: data["responses"][path])
        if result:
            name = next(n for n in ("patrick", "eda") if mapping[data["config"][n]["requester"]] == result[0])
            print(name, result[1])
        else:
            print("Ignored")
    elif len(sys.argv) == 2 and not sys.argv[1].startswith("-"):
        serve(sys.argv[1])
    else:
        sys.exit("Expected --dry-run or Seerr hostname")
