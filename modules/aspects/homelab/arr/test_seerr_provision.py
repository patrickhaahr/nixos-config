import unittest

import seerr_provision

SONARR = {"name": "Sonarr", "hostname": "127.0.0.1", "port": 8989, "apiKey": "key", "activeDirectory": "/media/shows", "isDefault": True}
RADARR = {"name": "Radarr", "hostname": "127.0.0.1", "port": 7878, "apiKey": "key", "activeDirectory": "/media/movies", "minimumAvailability": "released"}
PROFILES = [{"id": 1, "name": "Any"}, {"id": 4, "name": "HD-1080p"}]
DESIRED = {
    "network": {"trustProxy": True},
    "servers": {
        "sonarr": {"qualityProfile": "hd-1080P", "server": SONARR},
        "radarr": {"qualityProfile": "HD-1080p", "server": RADARR},
    },
}
PROFILE = {"activeProfileId": 4, "activeProfileName": "HD-1080p"}


def existing(sonarr=(), radarr=(), network=None, profiles=PROFILES):
    return {
        "qualityprofile": {"sonarr": profiles, "radarr": profiles},
        "sonarr": list(sonarr),
        "radarr": list(radarr),
        "network": network or {"trustProxy": True, "csrfProtection": False},
    }


class Servers(unittest.TestCase):
    def test_creates_absent_servers_with_the_profile_resolved_by_name_as_the_app_spells_it(self):
        self.assertEqual(seerr_provision.plan(DESIRED, existing()), [
            ("POST", "settings/sonarr", {**SONARR, **PROFILE}),
            ("POST", "settings/radarr", {**RADARR, **PROFILE}),
        ])

    def test_overlays_declared_keys_on_the_stored_server_keeping_ui_fields_and_dropping_the_id(self):
        stored = {**SONARR, **PROFILE, "id": 0, "name": "sonarr", "port": 1, "tags": [3], "externalUrl": "https://sonarr.example"}
        requests = seerr_provision.plan(DESIRED, existing([stored], [{**RADARR, **PROFILE, "id": 2}]))
        self.assertEqual(requests, [("PUT", "settings/sonarr/0", {**SONARR, **PROFILE, "tags": [3], "externalUrl": "https://sonarr.example"})])

    def test_a_converged_state_sends_nothing(self):
        state = existing([{**SONARR, **PROFILE, "id": 0, "tags": [3]}], [{**RADARR, **PROFILE, "id": 1}])
        self.assertEqual(seerr_provision.plan(DESIRED, state), [])

    def test_leaves_servers_of_other_names_alone(self):
        other = {"id": 0, "name": "Sonarr 4K", "is4k": True}
        [(method, path, _)] = seerr_provision.plan({**DESIRED, "servers": {"sonarr": DESIRED["servers"]["sonarr"]}}, existing([other]))
        self.assertEqual((method, path), ("POST", "settings/sonarr"))

    def test_refuses_to_guess_between_servers_of_that_name(self):
        twins = [{"id": 0, "name": "Sonarr"}, {"id": 1, "name": "SONARR"}]
        with self.assertRaisesRegex(seerr_provision.Invalid, "sonarr: 2 servers are named Sonarr"):
            seerr_provision.plan(DESIRED, existing(twins))

    def test_fails_when_the_profile_is_missing_or_ambiguous(self):
        with self.assertRaisesRegex(seerr_provision.Invalid, "sonarr: 0 quality profiles are named hd-1080P"):
            seerr_provision.plan(DESIRED, existing(profiles=[{"id": 1, "name": "Any"}]))
        with self.assertRaisesRegex(seerr_provision.Invalid, "2 quality profiles"):
            seerr_provision.plan(DESIRED, existing(profiles=[{"id": 1, "name": "HD-1080p"}, {"id": 2, "name": "hd-1080p"}]))


class Network(unittest.TestCase):
    def test_posts_only_the_declared_keys_when_one_differs(self):
        state = existing([{**SONARR, **PROFILE, "id": 0}], [{**RADARR, **PROFILE, "id": 1}], {"trustProxy": False, "csrfProtection": True})
        self.assertEqual(seerr_provision.plan(DESIRED, state), [("POST", "settings/network", {"trustProxy": True})])


if __name__ == "__main__":
    unittest.main()
