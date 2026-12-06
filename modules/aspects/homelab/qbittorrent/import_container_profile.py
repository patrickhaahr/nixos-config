import argparse
import pathlib
import shutil
import sys

CONFIG_FILES = (
    "qBittorrent-data.conf",
    "categories.json",
    "watched_folders.json",
    "rss/feeds.json",
    "rss/download_rules.json",
)
DATA_DIRECTORIES = ("BT_backup", "rss/articles")


def decode(data, at=0):
    kind = data[at : at + 1]
    if kind == b"i":
        end = data.index(b"e", at)
        return int(data[at + 1 : end]), end + 1
    if kind == b"l":
        at += 1
        items = []
        while data[at : at + 1] != b"e":
            item, at = decode(data, at)
            items.append(item)
        return items, at + 1
    if kind == b"d":
        at += 1
        entries = {}
        while data[at : at + 1] != b"e":
            key, at = decode(data, at)
            entries[key], at = decode(data, at)
        return entries, at + 1
    colon = data.index(b":", at)
    start = colon + 1
    end = start + int(data[at:colon])
    return data[start:end], end


def paths_outside(resume, media_tree):
    absolute = [value for value in resume.values() if isinstance(value, bytes) and value.startswith(b"/")]
    absolute += [name for name in resume.get(b"mapped_files", []) if name.startswith(b"/")]
    paths = [pathlib.PurePosixPath(value.decode(errors="replace")) for value in absolute]
    return [str(path) for path in paths if ".." in path.parts or not path.is_relative_to(media_tree)]


def problems(source, destination, media_tree):
    if not (source / "BT_backup").is_dir():
        return [f"{source} holds no BT_backup directory"]
    if (source / "torrents.db").exists():
        return [f"{source} keeps resume data in torrents.db, which this import does not check"]
    if (destination / ".migrated").exists():
        return [f"{destination} already carries the migrated marker"]
    return [
        f"{resume.name}: {path} is outside {media_tree}"
        for resume in sorted((source / "BT_backup").glob("*.fastresume"))
        for path in paths_outside(decode(resume.read_bytes())[0], media_tree)
    ]


def lay_out(source, destination):
    profile = destination / "qBittorrent"
    for name in DATA_DIRECTORIES:
        target = profile / "data" / name
        shutil.rmtree(target, ignore_errors=True)
        if (source / name).is_dir():
            shutil.copytree(source / name, target)
    for name in CONFIG_FILES:
        target = profile / "config" / name
        target.unlink(missing_ok=True)
        if (source / name).is_file():
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source / name, target)
    return profile


def main(arguments):
    parser = argparse.ArgumentParser(
        description="Copy a linuxserver.io qBittorrent profile into the native layout, "
        "refusing while any torrent's path is outside the media tree."
    )
    parser.add_argument("source", type=pathlib.Path, help="the container's /config/qBittorrent")
    parser.add_argument("destination", type=pathlib.Path, help="the state directory bound onto the profile directory")
    parser.add_argument("--media-tree", type=pathlib.PurePosixPath, default=pathlib.PurePosixPath("/mnt/hdd/media"))
    options = parser.parse_args(arguments)

    found = problems(options.source, options.destination, options.media_tree)
    if found:
        print("\n".join(found), file=sys.stderr)
        return 1
    profile = lay_out(options.source, options.destination)
    torrents = len(list((profile / "data" / "BT_backup").glob("*.fastresume")))
    print(f"{torrents} torrents, all under {options.media_tree}, laid out in {profile}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
