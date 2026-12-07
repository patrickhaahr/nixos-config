import unittest

import prepare_bazarr


class Merge(unittest.TestCase):
    def test_declares_nested_keys_and_keeps_every_other_key(self):
        existing = {
            "general": {"ip": "*", "flask_secret_key": "kept", "serie_default_profile": 3},
            "jellyfin": {"series_library_ids": ["abc"], "url": ""},
            "addic7ed": {"username": ""},
        }
        declared = {"general": {"ip": "127.0.0.1"}, "jellyfin": {"url": "https://jellyfin.example"}, "auth": {"type": "form"}}
        self.assertEqual(prepare_bazarr.merge(existing, declared), {
            "general": {"ip": "127.0.0.1", "flask_secret_key": "kept", "serie_default_profile": 3},
            "jellyfin": {"series_library_ids": ["abc"], "url": "https://jellyfin.example"},
            "addic7ed": {"username": ""},
            "auth": {"type": "form"},
        })

    def test_replaces_declared_lists_and_scalars_whole(self):
        existing = {"general": {"enabled_providers": ["embeddedsubtitles", "gestdown"], "port": "6767"}}
        declared = {"general": {"enabled_providers": ["gestdown"], "port": 6767}}
        self.assertEqual(prepare_bazarr.merge(existing, declared), declared)

    def test_starts_from_nothing_when_bazarr_never_ran(self):
        declared = {"general": {"ip": "127.0.0.1"}}
        self.assertEqual(prepare_bazarr.merge({}, declared), declared)


if __name__ == "__main__":
    unittest.main()
