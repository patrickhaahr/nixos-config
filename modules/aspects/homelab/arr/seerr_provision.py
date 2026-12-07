import argparse
import json
import os
import pathlib
import sys
import time

from provision import Failed, Invalid, client, resolve, wait


def without_id(record):
    return {key: value for key, value in record.items() if key != "id"}


def quality_profile(name, profiles):
    named = [profile for profile in profiles if profile["name"].casefold() == name.casefold()]
    if len(named) != 1:
        raise Invalid(f"{len(named)} quality profiles are named {name}")
    [profile] = named
    return {"activeProfileId": profile["id"], "activeProfileName": profile["name"]}


def server_request(kind, declared, servers):
    named = [server for server in servers if (server.get("name") or "").casefold() == declared["name"].casefold()]
    if len(named) > 1:
        raise Invalid(f"{len(named)} servers are named {declared['name']}")
    if not named:
        return ("POST", f"settings/{kind}", declared)
    [current] = named
    merged = without_id({**current, **declared})
    if merged == without_id(current):
        return None
    return ("PUT", f"settings/{kind}/{current['id']}", merged)


def plan(desired, existing):
    requests = []
    for kind, spec in desired["servers"].items():
        try:
            declared = {**spec["server"], **quality_profile(spec["qualityProfile"], existing["qualityprofile"][kind])}
            requests.append(server_request(kind, declared, existing[kind]))
        except Invalid as error:
            raise Invalid(f"{kind}: {error}") from None
    network = existing["network"]
    if any(network.get(key) != value for key, value in desired["network"].items()):
        requests.append(("POST", "settings/network", desired["network"]))
    return [request for request in requests if request is not None]


def main(arguments):
    parser = argparse.ArgumentParser(
        description="Converge Seerr onto the Sonarr and Radarr servers and network settings Nix declares, once its setup wizard is done."
    )
    parser.add_argument("desired", type=pathlib.Path, help="the desired state, with credential placeholders")
    parser.add_argument("--timeout", type=float, default=300, help="seconds to wait for the APIs to answer")
    options = parser.parse_args(arguments)

    credentials = pathlib.Path(os.environ["CREDENTIALS_DIRECTORY"])
    deadline = time.monotonic() + options.timeout
    try:
        desired = resolve(json.loads(options.desired.read_text()), lambda name: (credentials / name).read_text())
        api = client(desired["url"], desired["apiKey"])
        if not wait(desired["url"], api, deadline, "settings/public")["initialized"]:
            print("Seerr's setup wizard has not been completed; nothing to converge until it is", flush=True)
            return 0
        existing = {"qualityprofile": {}, "network": api("GET", "settings/network")}
        for kind, spec in desired["servers"].items():
            app = client(spec["url"], spec["apiKey"])
            wait(spec["url"], app, deadline)
            existing["qualityprofile"][kind] = app("GET", "qualityprofile")
            existing[kind] = api("GET", f"settings/{kind}")
        for method, path, body in plan(desired, existing):
            print(f"{method} {path}", flush=True)
            api(method, path, body)
    except (Invalid, Failed, OSError) as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
