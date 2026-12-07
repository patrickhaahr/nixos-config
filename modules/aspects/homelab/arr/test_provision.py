import unittest

import provision


def field(name, value=None):
    return {"name": name, "value": value, "label": name.title()}


def client(name, identifier=None, implementation="QBittorrent", **values):
    found = {
        "name": name,
        "implementation": implementation,
        "enable": False,
        "priority": 1,
        "fields": [field("host", "localhost"), field("password", "********"), field("tvCategory", values.get("tv"))],
    }
    if identifier is not None:
        found["id"] = identifier
    return found


QBITTORRENT = {
    "implementation": "QBittorrent",
    "enable": True,
    "fields": {"host": "127.0.0.1", "password": "secret", "tvCategory": "tv"},
}


def existing(clients=(), folders=()):
    return {
        "config/host": {"id": 1, "username": "", "password": "", "passwordConfirmation": "", "port": 8989},
        "rootfolder": [{"id": index, "path": path} for index, path in enumerate(folders, 1)],
        "downloadclient": list(clients),
        "downloadclient/schema": [client("", implementation="Transmission"), client("")],
    }


def desired(**changes):
    return {
        "host": {"username": "admin", "password": "pw", "passwordConfirmation": "pw"},
        "rootFolders": ["/media/shows"],
        "providers": {"downloadclient": {"qBittorrent": QBITTORRENT}},
        **changes,
    }


def values(body):
    return {item["name"]: item["value"] for item in body["fields"]}


class Plan(unittest.TestCase):
    def test_creates_what_is_missing_from_the_schema_of_its_implementation(self):
        requests = provision.plan(desired(), existing())
        self.assertEqual([(method, path) for method, path, _ in requests], [
            ("PUT", "config/host/1"),
            ("POST", "rootfolder"),
            ("POST", "downloadclient"),
        ])
        created = requests[2][2]
        self.assertEqual((created["name"], created["enable"], created["priority"]), ("qBittorrent", True, 1))
        self.assertEqual(values(created), {"host": "127.0.0.1", "password": "secret", "tvCategory": "tv"})
        self.assertEqual(created["fields"][0]["label"], "Host")

    def test_puts_the_whole_host_config_with_the_declared_login(self):
        _, _, body = provision.plan(desired(), existing())[0]
        self.assertEqual(body, {"id": 1, "username": "admin", "password": "pw", "passwordConfirmation": "pw", "port": 8989})

    def test_always_puts_an_existing_object_and_keeps_what_is_not_declared(self):
        found = client("qBittorrent", 7, tv="other")
        found["fields"].append(field("recentTvPriority", 1))
        [_, (method, path, body)] = provision.plan(desired(), existing([found], ["/media/shows/"]))
        self.assertEqual((method, path, body["id"], body["enable"]), ("PUT", "downloadclient/7", 7, True))
        self.assertEqual(values(body)["recentTvPriority"], 1)
        self.assertEqual(values(body)["password"], "secret")

    def test_matches_names_regardless_of_case_before_implementations(self):
        found = [client("qbittorrent", 3), client("Seedbox", 4)]
        self.assertEqual(provision.plan(desired(), existing(found))[-1][1], "downloadclient/3")

    def test_adopts_the_only_object_of_its_implementation_under_the_declared_name(self):
        _, path, body = provision.plan(desired(), existing([client("Local", 5)]))[-1]
        self.assertEqual((path, body["name"]), ("downloadclient/5", "qBittorrent"))

    def test_refuses_to_guess_between_objects_of_its_implementation(self):
        with self.assertRaisesRegex(provision.Invalid, "downloadclient qBittorrent: 2 objects match"):
            provision.plan(desired(), existing([client("Local", 5), client("Seedbox", 6)]))

    def test_leaves_other_objects_and_present_root_folders_alone(self):
        found = [client("qBittorrent", 3), client("Usenet", 4, implementation="Sabnzbd")]
        requests = provision.plan(desired(), existing(found, ["/media/shows", "/media/anime"]))
        self.assertEqual([path for _, path, _ in requests], ["config/host/1", "downloadclient/3"])

    def test_fails_on_keys_the_schema_does_not_have(self):
        typo = {**QBITTORRENT, "enabled": True, "fields": {"hots": "127.0.0.1"}}
        with self.assertRaisesRegex(provision.Invalid, "unknown keys: enabled, fields.hots"):
            provision.plan(desired(providers={"downloadclient": {"qBittorrent": typo}}), existing())
        with self.assertRaisesRegex(provision.Invalid, "unknown keys: user"):
            provision.plan(desired(host={"user": "admin"}), existing())

    def test_fails_on_an_implementation_the_schema_does_not_have(self):
        deluge = {**QBITTORRENT, "implementation": "Deluge"}
        with self.assertRaisesRegex(provision.Invalid, "no implementation Deluge"):
            provision.plan(desired(providers={"downloadclient": {"Deluge": deluge}}), existing())


def proxy(name, identifier=None, tags=()):
    found = {"name": name, "implementation": "FlareSolverr", "tags": list(tags), "fields": [field("host")]}
    if identifier is not None:
        found["id"] = identifier
    return found


def tagged(tags, *labels, proxies=()):
    state = {
        "tags": list(labels),
        "providers": {"indexerProxy": {"FlareSolverr": {"implementation": "FlareSolverr", "tags": ["flaresolverr"]}}},
    }
    found = {
        "tag": [{"id": identifier, "label": label} for identifier, label in tags],
        "indexerProxy": list(proxies),
        "indexerProxy/schema": [proxy("")],
    }
    return state, found


class Tags(unittest.TestCase):
    def test_resolves_an_existing_tag_by_label_to_its_id(self):
        state, found = tagged([(1, "other"), (4, "FlareSolverr")], "flaresolverr")
        self.assertEqual(provision.missing_tags(state, found), [])
        [(method, path, body)] = provision.plan(state, found)
        self.assertEqual((method, path, body["tags"]), ("POST", "indexerProxy", [4]))

    def test_creates_a_missing_tag_before_any_object_names_it(self):
        state, found = tagged([], "flaresolverr")
        self.assertEqual(provision.missing_tags(state, found), [("POST", "tag", {"label": "flaresolverr"})])
        with self.assertRaisesRegex(provision.Invalid, "indexerProxy FlareSolverr: tags not created yet: flaresolverr"):
            provision.plan(state, found)
        found["tag"].append({"id": 2, "label": "flaresolverr"})
        self.assertEqual(provision.plan(state, found)[0][2]["tags"], [2])

    def test_creates_only_the_missing_tags_and_puts_the_declared_ones_on_an_existing_object(self):
        state, found = tagged([(3, "flaresolverr")], "flaresolverr", "Private", "private", proxies=[proxy("FlareSolverr", 9, [5])])
        self.assertEqual(provision.missing_tags(state, found), [("POST", "tag", {"label": "private"})])
        [(method, path, body)] = provision.plan(state, found)
        self.assertEqual((method, path, body["tags"]), ("PUT", "indexerProxy/9", [3]))

    def test_fails_on_a_tag_label_that_is_not_declared(self):
        state, found = tagged([(3, "flaresolverr")])
        with self.assertRaisesRegex(provision.Invalid, "undeclared tags: flaresolverr"):
            provision.plan(state, found)


LANGUAGE = {
    "implementation": "LanguageSpecification",
    "implementationName": "Language",
    "negate": False,
    "required": False,
    "fields": [field("value", 0), field("exceptLanguage", False)],
}

NOT_ENGLISH = {"specifications": [{"implementation": "LanguageSpecification", "negate": True, "fields": {"value": 1}}]}


def formats(declared, found=()):
    state = {"customFormats": declared}
    return state, {"customformat": list(found), "customformat/schema": [LANGUAGE]}


class CustomFormats(unittest.TestCase):
    def test_creates_a_format_from_the_schema_of_each_specification(self):
        [(method, path, body)] = provision.plan(*formats({"Not English": NOT_ENGLISH}))
        self.assertEqual((method, path, body["name"], body["includeCustomFormatWhenRenaming"]), ("POST", "customformat", "Not English", False))
        [specification] = body["specifications"]
        self.assertEqual((specification["name"], specification["negate"], specification["required"]), ("Not English", True, False))
        self.assertEqual(values(specification), {"value": 1, "exceptLanguage": False})

    def test_replaces_the_specifications_of_the_format_of_that_name_and_keeps_the_rest(self):
        found = {"id": 4, "name": "not english", "includeCustomFormatWhenRenaming": True, "specifications": [{"name": "old"}]}
        [(method, path, body)] = provision.plan(*formats({"Not English": NOT_ENGLISH}, [found]))
        self.assertEqual((method, path, body["id"], body["name"]), ("PUT", "customformat/4", 4, "Not English"))
        self.assertTrue(body["includeCustomFormatWhenRenaming"])
        self.assertEqual([item["name"] for item in body["specifications"]], ["Not English"])

    def test_fails_on_unknown_keys_and_duplicate_specification_names(self):
        with self.assertRaisesRegex(provision.Invalid, "customFormats Not English: unknown keys: score"):
            provision.plan(*formats({"Not English": {**NOT_ENGLISH, "score": -1}}))
        twice = {"specifications": NOT_ENGLISH["specifications"] * 2}
        with self.assertRaisesRegex(provision.Invalid, "customFormats Not English: duplicate specification Not English"):
            provision.plan(*formats({"Not English": twice}))


def profile(identifier, *scores, **settings):
    return {
        "id": identifier,
        "name": f"profile {identifier}",
        "minFormatScore": 0,
        "formatItems": [{"format": index, "name": name, "score": score} for index, (name, score) in enumerate(scores, 1)],
        **settings,
    }


class QualityProfiles(unittest.TestCase):
    declared = {"minFormatScore": 0, "formatScores": {"not english": -10000}}

    def test_puts_every_profile_with_the_declared_scores_and_settings(self):
        found = [profile(1, ("Not English", 0), ("Other", 5), minFormatScore=-20000), profile(2, ("Not English", -10000))]
        requests = provision.quality_profiles(self.declared, found)
        self.assertEqual([(method, path) for method, path, _ in requests], [("PUT", "qualityprofile/1"), ("PUT", "qualityprofile/2")])
        body = requests[0][2]
        self.assertEqual(body["minFormatScore"], 0)
        self.assertEqual([(item["format"], item["score"]) for item in body["formatItems"]], [(1, -10000), (2, 5)])

    def test_fails_on_a_profile_without_a_scored_format_or_an_unknown_setting(self):
        with self.assertRaisesRegex(provision.Invalid, "quality profile profile 2: lacks formats: not english"):
            provision.quality_profiles(self.declared, [profile(1, ("Not English", 0)), profile(2)])
        with self.assertRaisesRegex(provision.Invalid, "quality profile profile 1: unknown keys: language"):
            provision.quality_profiles({"language": {"id": -1}}, [profile(1)])

    def test_fails_when_there_is_no_profile(self):
        with self.assertRaisesRegex(provision.Invalid, "no quality profiles"):
            provision.quality_profiles(self.declared, [])


class Resolve(unittest.TestCase):
    secrets = {"password": "hunter2\n", "sonarr_env": "OTHER=1\nSONARR__AUTH__APIKEY=abc\n"}

    def test_replaces_placeholders_anywhere_with_credentials(self):
        state = {
            "apiKey": {"$credential": "sonarr_env", "env": "SONARR__AUTH__APIKEY"},
            "providers": {"x": {"fields": {"password": {"$credential": "password"}, "port": 8080}}},
            "rootFolders": ["/media"],
        }
        self.assertEqual(provision.resolve(state, self.secrets.__getitem__), {
            "apiKey": "abc",
            "providers": {"x": {"fields": {"password": "hunter2", "port": 8080}}},
            "rootFolders": ["/media"],
        })

    def test_stores_the_hex_digest_of_a_credential_that_asks_for_one(self):
        self.assertEqual(
            provision.resolve({"$credential": "password", "digest": "md5"}, self.secrets.__getitem__),
            "2ab96390c7dbe3439de74d0c9b0b1767",
        )

    def test_fails_when_the_environment_file_lacks_the_key(self):
        with self.assertRaisesRegex(provision.Invalid, "no RADARR__AUTH__APIKEY"):
            provision.resolve({"$credential": "sonarr_env", "env": "RADARR__AUTH__APIKEY"}, self.secrets.__getitem__)


class Describe(unittest.TestCase):
    def test_names_validation_failures_without_their_attempted_values(self):
        payload = b'[{"propertyName": "Host", "errorMessage": "Unable to connect", "attemptedValue": "secret"}]'
        self.assertEqual(provision.describe(payload), "Host: Unable to connect")


if __name__ == "__main__":
    unittest.main()
