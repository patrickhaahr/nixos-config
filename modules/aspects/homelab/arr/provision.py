import argparse
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.request

CREDENTIAL = "$credential"


class Invalid(Exception):
    pass


class Failed(Exception):
    pass


def resolve(value, read):
    if isinstance(value, dict):
        if CREDENTIAL in value:
            text = read(value[CREDENTIAL])
            return env_value(text, value["env"]) if "env" in value else text.rstrip("\r\n")
        return {key: resolve(item, read) for key, item in value.items()}
    if isinstance(value, list):
        return [resolve(item, read) for item in value]
    return value


def env_value(text, name):
    for line in text.splitlines():
        key, _, value = line.partition("=")
        if key.strip() == name:
            return value.strip()
    raise Invalid(f"the environment file holds no {name}")


def overlay(base, declared):
    fields = declared.get("fields", {})
    known = {field["name"] for field in base.get("fields", [])}
    unknown = sorted(key for key in declared if key != "fields" and key not in base)
    unknown += sorted(f"fields.{name}" for name in fields if name not in known)
    if unknown:
        raise Invalid(f"unknown keys: {', '.join(unknown)}")
    merged = {**base, **{key: value for key, value in declared.items() if key != "fields"}}
    if fields:
        merged["fields"] = [
            {**field, "value": fields[field["name"]]} if field["name"] in fields else field
            for field in base["fields"]
        ]
    return merged


def match(name, implementation, existing):
    named = [item for item in existing if (item.get("name") or "").casefold() == name.casefold()]
    candidates = named or [item for item in existing if item.get("implementation") == implementation]
    if len(candidates) > 1:
        raise Invalid(f"{len(candidates)} objects match {name}")
    return candidates[0] if candidates else None


def template(implementation, schema):
    for candidate in schema:
        if candidate.get("implementation") == implementation:
            return candidate
    raise Invalid(f"the schema has no implementation {implementation}")


def normalise(path):
    return path.rstrip("/") or "/"


def plan(desired, existing):
    requests = []
    if "host" in desired:
        current = existing["config/host"]
        requests.append(("PUT", f"config/host/{current['id']}", overlay(current, desired["host"])))
    present = {normalise(folder["path"]) for folder in existing.get("rootfolder", [])}
    requests += [
        ("POST", "rootfolder", {"path": path})
        for path in desired.get("rootFolders", [])
        if normalise(path) not in present
    ]
    for kind, declared in desired.get("providers", {}).items():
        for name, spec in declared.items():
            try:
                current = match(name, spec["implementation"], existing[kind])
                if current is None:
                    base = template(spec["implementation"], existing[f"{kind}/schema"])
                    requests.append(("POST", kind, {**overlay(base, spec), "name": name}))
                else:
                    requests.append(("PUT", f"{kind}/{current['id']}", {**overlay(current, spec), "name": name}))
            except Invalid as error:
                raise Invalid(f"{kind} {name}: {error}") from None
    return requests


def fetch(api, desired):
    existing = {}
    if "host" in desired:
        existing["config/host"] = api("GET", "config/host")
    if desired.get("rootFolders"):
        existing["rootfolder"] = api("GET", "rootfolder")
    for kind in desired.get("providers", {}):
        existing[kind] = api("GET", kind)
        existing[f"{kind}/schema"] = api("GET", f"{kind}/schema")
    return existing


def describe(payload):
    try:
        errors = json.loads(payload)
    except ValueError:
        return payload[:300].decode(errors="replace")
    if isinstance(errors, list):
        return "; ".join(f"{error.get('propertyName')}: {error.get('errorMessage')}" for error in errors)
    if isinstance(errors, dict):
        return str(errors.get("message", errors.get("title", "")))
    return str(errors)


def client(url, key, timeout=120):
    def api(method, path, body=None):
        request = urllib.request.Request(
            f"{url}/{path}",
            method=method,
            data=None if body is None else json.dumps(body).encode(),
            headers={"X-Api-Key": key, "Content-Type": "application/json", "Accept": "application/json"},
        )
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                payload = response.read()
        except urllib.error.HTTPError as error:
            raise Failed(f"{method} {url}/{path} answered {error.code}: {describe(error.read())}") from None
        return json.loads(payload) if payload else None

    return api


def wait(url, api, deadline):
    while True:
        try:
            return api("GET", "system/status")
        except (OSError, Failed) as error:
            if time.monotonic() > deadline:
                raise Failed(f"{url} is still not answering: {error}") from None
            time.sleep(5)


def main(arguments):
    parser = argparse.ArgumentParser(
        description="Converge a Servarr app onto the objects Nix declares for it, leaving every other object alone."
    )
    parser.add_argument("desired", type=pathlib.Path, help="the desired state, with credential placeholders")
    parser.add_argument("--timeout", type=float, default=300, help="seconds to wait for the APIs to answer")
    options = parser.parse_args(arguments)

    credentials = pathlib.Path(os.environ["CREDENTIALS_DIRECTORY"])
    deadline = time.monotonic() + options.timeout
    try:
        desired = resolve(json.loads(options.desired.read_text()), lambda name: (credentials / name).read_text())
        for url, key in desired["waitFor"].items():
            wait(url, client(url, key), deadline)
        api = client(desired["url"], desired["apiKey"])
        for method, path, body in plan(desired, fetch(api, desired)):
            print(f"{method} {path}", flush=True)
            api(method, path, body)
    except (Invalid, Failed) as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
