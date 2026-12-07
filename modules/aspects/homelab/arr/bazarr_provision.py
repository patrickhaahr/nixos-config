import argparse
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

from provision import Failed, Invalid, resolve, wait

ANY_LANGUAGE = 65535
DEFAULT_PROFILES = ["serie_default_profile", "movie_default_profile"]
LIBRARY_TYPES = {"series": "tvshows", "movie": "movies"}
TITLES = {"series": ("sonarrSeriesId", "seriesid"), "movies": ("radarrId", "radarrid")}


def profile_items(languages):
    return [
        {"id": index, "language": language, "audio_exclude": "False", "audio_only_include": "False", "hi": "False", "forced": "False"}
        for index, language in enumerate(languages, start=1)
    ]


def comparable(items):
    return [tuple(item.get(key) for key in ("language", "hi", "forced", "audio_exclude", "audio_only_include")) for item in items]


def converge_profile(declared, profiles):
    items = profile_items(declared["languages"])
    named = [profile for profile in profiles if profile["name"].casefold() == declared["name"].casefold()]
    if len(named) > 1:
        raise Invalid(f"{len(named)} language profiles are named {declared['name']}")
    if named:
        [current] = named
        if comparable(current["items"]) == comparable(items):
            return current["profileId"], None
        kept = {item["id"] for item in items} | {ANY_LANGUAGE}
        replaced = {**current, "items": items, "cutoff": current["cutoff"] if current["cutoff"] in kept else None}
        return current["profileId"], [replaced if profile is current else profile for profile in profiles]
    profile_id = max((profile["profileId"] for profile in profiles), default=0) + 1
    created = {
        "profileId": profile_id,
        "name": declared["name"],
        "cutoff": None,
        "items": items,
        "mustContain": [],
        "mustNotContain": [],
        "originalFormat": False,
        "tag": None,
    }
    return profile_id, [*profiles, created]


def settings_form(declared, existing):
    form = []
    enabled = {language["code2"] for language in existing["languages"] if language["enabled"]}
    wanted = set(declared["languages"])
    if not wanted <= enabled:
        form += [("languages-enabled", code) for code in sorted(enabled | wanted)]
    profile_id, profiles = converge_profile(declared, existing["profiles"])
    if profiles is not None:
        form.append(("languages-profiles", json.dumps(profiles)))
    general = existing["settings"]["general"]
    form += [(f"settings-general-{key}", str(profile_id)) for key in DEFAULT_PROFILES if str(general.get(key)) != str(profile_id)]
    return profile_id, form


def library_form(libraries, stored):
    form, unresolved = [], []
    for kind, collection in LIBRARY_TYPES.items():
        matching = [library for library in libraries if library["type"] == collection]
        if not matching or not all(library["id"] for library in matching):
            if not stored.get(f"{kind}_library_ids"):
                unresolved.append(collection)
            continue
        wanted = {f"{kind}_library_ids": [library["id"] for library in matching], f"{kind}_library": [library["name"] for library in matching]}
        for key, values in wanted.items():
            if stored.get(key) != values:
                form += [(f"settings-jellyfin-{key}", value) for value in values]
    return form, unresolved


def assignments(profile_id, titles, id_key, form_key):
    return [
        pair
        for title in titles
        if title.get("profileId") is None
        for pair in ((form_key, str(title[id_key])), ("profileid", str(profile_id)))
    ]


def client(url, key, timeout=300):
    def api(method, path, form=None):
        request = urllib.request.Request(
            f"{url}/{path}",
            method=method,
            data=None if form is None else urllib.parse.urlencode(form).encode(),
            headers={"X-API-KEY": key, "Accept": "application/json"},
        )
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                payload = response.read()
        except urllib.error.HTTPError as error:
            raise Failed(f"{method} {url}/{path} answered {error.code}: {error.read()[:300].decode(errors='replace')}") from None
        return json.loads(payload) if payload else None

    return api


def post(api, path, form):
    print(f"POST {path} {' '.join(sorted({key for key, _ in form}))}", flush=True)
    api("POST", path, form)


def main(arguments):
    parser = argparse.ArgumentParser(
        description="Converge Bazarr onto the languages, profile and Jellyfin libraries Nix declares, posting only what differs."
    )
    parser.add_argument("desired", type=pathlib.Path, help="the desired state, with credential placeholders")
    parser.add_argument("--timeout", type=float, default=300, help="seconds to wait for the API to answer")
    options = parser.parse_args(arguments)

    credentials = pathlib.Path(os.environ["CREDENTIALS_DIRECTORY"])
    try:
        desired = resolve(json.loads(options.desired.read_text()), lambda name: (credentials / name).read_text())
        api = client(desired["url"], desired["apiKey"])
        wait(desired["url"], api, time.monotonic() + options.timeout)
        existing = {
            "settings": api("GET", "system/settings"),
            "languages": api("GET", "system/languages"),
            "profiles": api("GET", "system/languages/profiles"),
        }
        profile_id, form = settings_form(desired["profile"], existing)
        libraries, unresolved = library_form(api("GET", "jellyfin/libraries")["data"], existing["settings"]["jellyfin"])
        if form + libraries:
            post(api, "system/settings", form + libraries)
        for path, (id_key, form_key) in TITLES.items():
            pairs = assignments(profile_id, api("GET", f"{path}?profileid=none")["data"], id_key, form_key)
            if pairs:
                post(api, path, pairs)
        if unresolved:
            raise Failed(f"Jellyfin lists no {' or '.join(unresolved)} library, and Bazarr has none stored")
    except (Invalid, Failed, OSError) as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
