import pathlib
import tempfile
import unittest

import import_container_profile


def encode(value):
    if isinstance(value, int):
        return b"i%de" % value
    if isinstance(value, bytes):
        return b"%d:%s" % (len(value), value)
    if isinstance(value, list):
        return b"l" + b"".join(map(encode, value)) + b"e"
    return b"d" + b"".join(encode(key) + encode(item) for key, item in sorted(value.items())) + b"e"


def resume(changes):
    return encode(
        {
            b"qBt-downloadPath": b"/mnt/hdd/media/temp",
            b"qBt-savePath": b"/mnt/hdd/media/shows/Show",
            b"save_path": b"/mnt/hdd/media/shows/Show",
            b"pieces": bytes(range(256)),
            b"trackers": [[b"https://tracker.example/announce"]],
            b"active_time": 12,
            **changes,
        }
    )


def saved_at(path):
    return resume({b"qBt-savePath": path, b"save_path": path})


class ImportContainerProfile(unittest.TestCase):
    def setUp(self):
        root = pathlib.Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.source = root / "container" / "qBittorrent"
        self.destination = root / "state"
        for directory in ("BT_backup", "rss/articles", "logs", "GeoDB"):
            (self.source / directory).mkdir(parents=True)
        self.destination.mkdir()
        self.write("BT_backup/aaaa.fastresume", resume({}))
        self.write("BT_backup/aaaa.torrent", b"d4:infod4:name4:Showee")
        self.write("rss/articles/feed.json", b"[]")
        self.write("rss/feeds.json", b"{}")
        self.write("categories.json", b"{}")
        self.write("qBittorrent-data.conf", b"[Stats]\n")
        self.write("qBittorrent.conf", b"[Preferences]\n")
        self.write("lockfile", b"")
        self.write("logs/qbittorrent.log", b"old")
        self.write("GeoDB/dbip-country-lite.mmdb", b"db")

    def write(self, name, content):
        (self.source / name).write_bytes(content)

    def run_import(self):
        return import_container_profile.main([str(self.source), str(self.destination)])

    def laid_out(self):
        return sorted(
            str(path.relative_to(self.destination)) for path in self.destination.rglob("*") if path.is_file()
        )

    def test_splits_the_merged_container_directory_into_config_and_data(self):
        self.assertEqual(self.run_import(), 0)
        self.assertEqual(
            self.laid_out(),
            [
                "qBittorrent/config/categories.json",
                "qBittorrent/config/qBittorrent-data.conf",
                "qBittorrent/config/rss/feeds.json",
                "qBittorrent/data/BT_backup/aaaa.fastresume",
                "qBittorrent/data/BT_backup/aaaa.torrent",
                "qBittorrent/data/rss/articles/feed.json",
            ],
        )
        self.assertEqual(
            (self.destination / "qBittorrent/data/BT_backup/aaaa.fastresume").read_bytes(),
            (self.source / "BT_backup/aaaa.fastresume").read_bytes(),
        )

    def test_refuses_a_torrent_saved_inside_the_container(self):
        self.write("BT_backup/bbbb.fastresume", saved_at(b"/downloads/Show"))
        self.assertEqual(self.run_import(), 1)
        self.assertEqual(self.laid_out(), [])

    def test_refuses_a_download_path_under_the_container_config(self):
        self.write("BT_backup/bbbb.fastresume", resume({b"qBt-downloadPath": b"/config/temp"}))
        self.assertEqual(self.run_import(), 1)

    def test_refuses_a_path_that_climbs_out_of_the_media_tree(self):
        self.write("BT_backup/bbbb.fastresume", saved_at(b"/mnt/hdd/media/../private"))
        self.assertEqual(self.run_import(), 1)

    def test_refuses_a_file_renamed_to_an_absolute_path(self):
        self.write("BT_backup/bbbb.fastresume", resume({b"mapped_files": [b"Show/e01.mkv", b"/config/e02.mkv"]}))
        self.assertEqual(self.run_import(), 1)

    def test_accepts_a_torrent_with_no_download_path(self):
        self.write("BT_backup/bbbb.fastresume", resume({b"qBt-downloadPath": b""}))
        self.assertEqual(self.run_import(), 0)

    def test_a_second_run_drops_torrents_removed_since_the_first(self):
        self.write("BT_backup/bbbb.fastresume", resume({}))
        self.assertEqual(self.run_import(), 0)
        (self.source / "BT_backup/bbbb.fastresume").unlink()
        (self.source / "categories.json").unlink()
        self.assertEqual(self.run_import(), 0)
        self.assertNotIn("qBittorrent/data/BT_backup/bbbb.fastresume", self.laid_out())
        self.assertNotIn("qBittorrent/config/categories.json", self.laid_out())

    def test_refuses_to_overwrite_state_that_already_went_live(self):
        (self.destination / ".migrated").touch()
        self.assertEqual(self.run_import(), 1)
        self.assertEqual(self.laid_out(), [".migrated"])

    def test_refuses_resume_data_kept_in_sqlite(self):
        self.write("torrents.db", b"SQLite format 3")
        self.assertEqual(self.run_import(), 1)


if __name__ == "__main__":
    unittest.main()
