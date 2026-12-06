import base64
import hashlib
import json
import pathlib
import re
import tempfile
import unittest

import prepare_profile


def verify(stored, password):
    salt, digest = re.fullmatch(r'"@ByteArray\((.+):(.+)\)"', stored).groups()
    expected = hashlib.pbkdf2_hmac("sha512", password.encode(), base64.b64decode(salt), 100000, 64)
    return len(base64.b64decode(salt)) == 16 and base64.b64decode(digest) == expected


class PasswordHash(unittest.TestCase):
    def test_matches_the_hash_qbittorrent_stores_for_its_default_password(self):
        salt = base64.b64decode("6DIf26VOpTCYbgNiO6DAFQ==")
        self.assertEqual(
            prepare_profile.password_hash("adminadmin", salt),
            '"@ByteArray(6DIf26VOpTCYbgNiO6DAFQ==:e6241eaAWGzRotQZvVA5/up9fj5wwSAThLgXI2lVMsYTu1StUgX9MgmElU3Sa/M8fs+zqwZv9URiUOObjqJGNw==)"',
        )


class MergeCategories(unittest.TestCase):
    def test_declares_save_paths_and_keeps_everything_else(self):
        existing = {
            "tv": {"save_path": "/old/tv", "download_path": False},
            "music": {"save_path": "/media/music"},
        }
        self.assertEqual(
            prepare_profile.merge_categories(existing, {"tv": "/media/downloads/tv", "movies": "/media/downloads/movies"}),
            {
                "tv": {"save_path": "/media/downloads/tv", "download_path": False},
                "music": {"save_path": "/media/music"},
                "movies": {"save_path": "/media/downloads/movies"},
            },
        )


class Main(unittest.TestCase):
    def setUp(self):
        root = pathlib.Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.config = root / "config"
        self.config.mkdir()
        (self.config / "qBittorrent.conf").write_text("[Preferences]\nWebUI\\Password_PBKDF2=@webui-password@\n")
        (root / "password").write_text("hunter2\n")
        (root / "categories.json").write_text(json.dumps({"tv": "/media/downloads/tv"}))
        self.arguments = [
            str(self.config),
            "--password-file", str(root / "password"),
            "--placeholder", "@webui-password@",
            "--categories", str(root / "categories.json"),
        ]

    def test_hashes_the_password_into_the_config_with_a_fresh_salt(self):
        self.assertEqual(prepare_profile.main(self.arguments), 0)
        stored = (self.config / "qBittorrent.conf").read_text().splitlines()[1].removeprefix("WebUI\\Password_PBKDF2=")
        self.assertTrue(verify(stored, "hunter2"))

    def test_writes_categories_with_or_without_a_previous_file(self):
        prepare_profile.main(self.arguments)
        self.assertEqual(json.loads((self.config / "categories.json").read_text()), {"tv": {"save_path": "/media/downloads/tv"}})
        (self.config / "categories.json").write_text(json.dumps({"books": {"save_path": "/media/books"}}))
        prepare_profile.main(self.arguments)
        self.assertEqual(sorted(json.loads((self.config / "categories.json").read_text())), ["books", "tv"])


if __name__ == "__main__":
    unittest.main()
